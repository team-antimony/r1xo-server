// Clean-room multiplayer engine callback dispatch table.
// SPDX-License-Identifier: AGPL-3.0-or-later

CodeCallback_StartGameType()
{
	if ( !isDefined( level.gametypestarted ) || !level.gametypestarted )
	{
		[[ level.callbackStartGameType ]]();
		level.gametypestarted = true;
	}
}

CodeCallback_PlayerConnect()
{
	self endon( "disconnect" );
	[[ level.callbackPlayerConnect ]]();
}

CodeCallback_PlayerDisconnect()
{
	self notify( "disconnect" );
	[[ level.callbackPlayerDisconnect ]]();
}

CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	self endon( "disconnect" );
	[[ level.callbackPlayerDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	[[ level.callbackPlayerKilled ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	[[ level.callbackPlayerLastStand ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_VehicleDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName )
{
	if ( isDefined( self.damageCallback ) )
		self [[ self.damageCallback ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName );
	else if ( isDefined( level.callbackVehicleDamage ) )
		self [[ level.callbackVehicleDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset, modelIndex, partName );
}

CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( isDefined( level.callbackActorDamage ) )
		self [[ level.callbackActorDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_ActorKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	if ( isDefined( level.callbackActorKilled ) )
		self [[ level.callbackActorKilled ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset );
}

CodeCallback_HostMigration()
{
	if ( isDefined( level.callbackHostMigration ) )
		[[ level.callbackHostMigration ]]();
}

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
	level.callbackStartGameType = maps\mp\gametypes\_gamelogic::Callback_StartGameType;
	level.callbackPlayerConnect = maps\mp\gametypes\_playerlogic::Callback_PlayerConnect;
	level.callbackPlayerDisconnect = maps\mp\gametypes\_playerlogic::Callback_PlayerDisconnect;
	level.callbackPlayerDamage = maps\mp\gametypes\_damage::Callback_PlayerDamage;
	level.callbackPlayerKilled = maps\mp\gametypes\_damage::Callback_PlayerKilled;
	level.callbackPlayerLastStand = maps\mp\gametypes\_damage::Callback_PlayerLastStand;
	level.callbackHostMigration = maps\mp\gametypes\_hostmigration::Callback_HostMigration;
}

AbortLevel()
{
	println( "Aborting level - gametype is not supported" );
	level.callbackStartGameType = ::callbackVoid;
	level.callbackPlayerConnect = ::callbackVoid;
	level.callbackPlayerDisconnect = ::callbackVoid;
	level.callbackPlayerDamage = ::callbackVoid;
	level.callbackPlayerKilled = ::callbackVoid;
	level.callbackPlayerLastStand = ::callbackVoid;
	setDvar( "g_gametype", "dm" );
	exitLevel( false );
}

callbackVoid()
{
}
