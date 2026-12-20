// Clean-room zarena callback wiring for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

SetupCallbacks()
{
	SetDefaultCallbacks();
	level.iDFLAGS_RADIUS = 1;
	level.iDFLAGS_NO_ARMOR = 2;
	level.iDFLAGS_NO_KNOCKBACK = 4;
	level.iDFLAGS_PENETRATION = 8;
	level.iDFLAGS_STUN = 16;
	level.iDFLAGS_SHIELD_EXPLOSIVE_IMPACT = 32;
	level.iDFLAGS_SHIELD_EXPLOSIVE_IMPACT_HUGE = 64;
	level.iDFLAGS_SHIELD_EXPLOSIVE_SPLASH = 128;
	level.iDFLAGS_NO_TEAM_PROTECTION = 256;
	level.iDFLAGS_NO_PROTECTION = 512;
	level.iDFLAGS_PASSTHRU = 1024;
}

SetDefaultCallbacks()
{
	level.callbackStartGameType = ::CodeCallback_StartGameType;
	level.callbackPlayerConnect = ::CodeCallback_PlayerConnect;
	level.callbackPlayerDisconnect = ::CodeCallback_PlayerDisconnect;
	level.callbackPlayerDamage = ::CodeCallback_PlayerDamage;
	level.callbackPlayerKilled = ::CodeCallback_PlayerKilled;
	level.callbackPlayerLastStand = ::CodeCallback_PlayerLastStand;
	level.callbackActorDamage = ::CodeCallback_ActorDamage;
	level.callbackActorKilled = ::CodeCallback_ActorKilled;
	level.callbackVehicleDamage = ::CodeCallback_VehicleDamage;
	level.callbackCodeEndGame = ::CodeCallback_CodeEndGame;
}

AbortLevel()
{
	printConsole( "CoDOL zarena: level aborted\n" );
	exitLevel( false );
}

CodeCallback_StartGameType()
{
	if ( !isDefined( level.gametypeStarted ) || !level.gametypeStarted )
	{
		level.gametypeStarted = true;
		maps\mp\gametypes\_zarena::start_game();
	}
}

CodeCallback_PlayerConnect()
{
	self endon( "disconnect" );
	maps\mp\gametypes\_zarena::player_connect();
}

CodeCallback_PlayerDisconnect()
{
	self notify( "disconnect" );
	maps\mp\gametypes\_zarena::player_disconnect();
}

CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	self endon( "disconnect" );
	maps\mp\gametypes\_zarena::player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	maps\mp\gametypes\_zarena::player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	maps\mp\gametypes\_zarena::player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	maps\mp\gametypes\_zarena_spawner::actor_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_ActorKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	maps\mp\gametypes\_zarena_spawner::actor_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset );
}

CodeCallback_VehicleDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName )
{
}

CodeCallback_ScriptCommand( command, arguments )
{
}

CodeCallback_CodeEndGame()
{
	maps\mp\gametypes\_zarena::code_end_game();
}
