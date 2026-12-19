// Clean-room zm callback setup wiring for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

callbackVoid()
{
}

SetupCallbacks()
{
	SetDefaultCallbacks();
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
	zm_log( "Aborting level - gametype is not supported" );
	exitLevel( false );
}

CodeCallback_StartGameType()
{
	if ( !isDefined( level.gametypestarted ) || !level.gametypestarted )
	{
		maps\mp\gametypes\_zombiemode::start_game();
		level.gametypestarted = true;
	}
}

CodeCallback_PlayerConnect()
{
	self endon( "disconnect" );
	maps\mp\gametypes\_zombiemode::player_connect();
}

CodeCallback_PlayerDisconnect()
{
	self notify( "disconnect" );
	maps\mp\gametypes\_zombiemode::player_disconnect();
}

CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	self endon( "disconnect" );
	maps\mp\gametypes\_zombiemode::player_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	maps\mp\gametypes\_zombiemode::player_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	maps\mp\gametypes\_zombiemode::callback_player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	maps\mp\gametypes\_zm_spawner::actor_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_ActorKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	maps\mp\gametypes\_zm_spawner::actor_killed( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset );
}

CodeCallback_VehicleDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName )
{
}

default_vehicle_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName )
{
}

CodeCallback_ScriptCommand( command, arguments )
{
}

CodeCallback_CodeEndGame()
{
	maps\mp\gametypes\_zombiemode::code_end_game();
}
