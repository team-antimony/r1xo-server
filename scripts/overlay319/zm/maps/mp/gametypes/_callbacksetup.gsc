// Clean-room ZM callback setup for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\utility;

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
	level.callbackStartGameType = maps\mp\gametypes\_zombiemode::main_start;
	level.callbackPlayerConnect = maps\mp\gametypes\_zombiemode::player_connect;
	level.callbackPlayerDisconnect = maps\mp\gametypes\_zombiemode::player_disconnect;
	level.callbackPlayerDamage = maps\mp\gametypes\_zombiemode::player_damage;
	level.callbackPlayerKilled = maps\mp\gametypes\_zombiemode::player_killed;
	level.callbackPlayerLastStand = maps\mp\gametypes\_zm_laststand::player_laststand;
	level.callbackActorDamage = maps\mp\gametypes\_zm_spawner::actor_damage;
	level.callbackActorKilled = maps\mp\gametypes\_zm_spawner::actor_killed;
	level.callbackVehicleDamage = ::default_vehicle_damage;
	level.callbackEndGame = maps\mp\gametypes\_zombiemode::end_game;
	level.callbackCodeEndGame = maps\mp\gametypes\_zombiemode::end_game;
}

CodeCallback_StartGameType()
{
	if ( !isDefined( level.gametypeStarted ) )
	{
		level.gametypeStarted = true;
		if ( isDefined( level.callbackStartGameType ) )
		{
			[[ level.callbackStartGameType ]]();
		}
	}
}

CodeCallback_PlayerConnect()
{
	self endon( "disconnect" );
	if ( isDefined( level.callbackPlayerConnect ) )
	{
		self [[ level.callbackPlayerConnect ]]();
	}
}

CodeCallback_PlayerDisconnect()
{
	self notify( "disconnect" );
	if ( isDefined( level.callbackPlayerDisconnect ) )
	{
		self [[ level.callbackPlayerDisconnect ]]();
	}
}

CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	self endon( "disconnect" );
	if ( isDefined( level.callbackPlayerDamage ) )
	{
		self [[ level.callbackPlayerDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
	}
}

CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	if ( isDefined( level.callbackPlayerKilled ) )
	{
		self [[ level.callbackPlayerKilled ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
	}
}

CodeCallback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	if ( isDefined( level.callbackPlayerLastStand ) )
	{
		self [[ level.callbackPlayerLastStand ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
	}
}

CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( isDefined( level.callbackActorDamage ) )
	{
		self [[ level.callbackActorDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
	}
}

CodeCallback_ActorKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	if ( isDefined( level.callbackActorKilled ) )
	{
		self [[ level.callbackActorKilled ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset );
	}
}

CodeCallback_VehicleDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName )
{
	if ( isDefined( level.callbackVehicleDamage ) )
	{
		self [[ level.callbackVehicleDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName );
	}
}

CodeCallback_ScriptCommand( command, arguments )
{
	if ( isDefined( level.callbackScriptCommand ) )
	{
		self [[ level.callbackScriptCommand ]]( command, arguments );
	}
}

default_vehicle_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName )
{
}

AbortLevel()
{
	exitLevel( false );
}
