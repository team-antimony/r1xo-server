// coop asset-category callback setup.  SPDX-License-Identifier: AGPL-3.0-or-later
//
// This file shadows the shared maps/mp/gametypes/_callbacksetup.gsc for a coop
// match only.  Scr_ReadFile probes <nativeOverlay>/<category>/<name> ahead of
// <nativeOverlay>/<name> (src/codol/script/codol_script_source.c,
// CODOL_ReadScriptSourceWithNativeOverlayForZone), and the engine binds its six
// mandatory labels by the same module name for every asset category
// (GScr_LoadGameTypeScript, src/scr_vm_main.c), so the module name is all that
// is shared -- the file the VM compiles is this one.
//
// It exists because the shared _callbacksetup's SetDefaultCallbacks names
// maps\mp\gametypes\_gamelogic, \_playerlogic, \_damage and \_hostmigration as
// function pointers.  A GSC function reference is a compile-time dependency, so
// merely loading that file compiles the entire multiplayer gametype chain,
// which precaches multiplayer assets out of common_gametype_mp -- a zone a coop
// match does not mount (it mounts common_gametype_coop plus the coop session
// zone).  Nothing in this file names a multiplayer module.
//
// The callbacks the engine demands and their dispatch shape follow the IW4
// maps/mp/gametypes/_callbacksetup.gsc contract.  CodeCallback_ScriptCommand is
// omitted exactly as IW4 omits it (the engine loads it with errorIfMissing=0);
// host migration callbacks are omitted because this server has no host
// migration.

/*================
Called by code after the level's main script function has run.
================*/
CodeCallback_StartGameType()
{
	if ( !isDefined( level.gametypestarted ) || !level.gametypestarted )
	{
		[[ level.callbackStartGameType ]]();

		level.gametypestarted = true;
	}
}

/*================
Called when a player begins connecting to the server.
================*/
CodeCallback_PlayerConnect()
{
	self endon( "disconnect" );
	[[ level.callbackPlayerConnect ]]();
}

/*================
Called when a player drops from the server.
================*/
CodeCallback_PlayerDisconnect()
{
	self notify( "disconnect" );
	[[ level.callbackPlayerDisconnect ]]();
}

/*================
Called when a player has taken damage.
================*/
CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	self endon( "disconnect" );
	[[ level.callbackPlayerDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

/*================
Called when a player has been killed.
================*/
CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	[[ level.callbackPlayerKilled ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

/*================
Called when a player has been killed but is eligible for last stand.
The firing range has no downed/revive state: the coop default forwards to the
killed path (see _coopmode.gsc Callback_PlayerLastStand).
================*/
CodeCallback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	[[ level.callbackPlayerLastStand ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

/*================
Called when code is forcibly ending the game.
================*/
CodeCallback_CodeEndGame()
{
	[[ level.callbackCodeEndGame ]]();
}

/*================
Damage flags used in the playerDamage callback.  Code-defined values; identical
to the multiplayer table because they are the engine's, not the gametype's.
================*/
SetupDamageFlags()
{
	level.iDFLAGS_RADIUS						= 1;
	level.iDFLAGS_NO_ARMOR						= 2;
	level.iDFLAGS_NO_KNOCKBACK					= 4;
	level.iDFLAGS_PENETRATION					= 8;
	level.iDFLAGS_STUN							= 16;
	level.iDFLAGS_SHIELD_EXPLOSIVE_IMPACT		= 32;
	level.iDFLAGS_SHIELD_EXPLOSIVE_IMPACT_HUGE	= 64;
	level.iDFLAGS_SHIELD_EXPLOSIVE_SPLASH		= 128;

	level.iDFLAGS_NO_TEAM_PROTECTION			= 256;
	level.iDFLAGS_NO_PROTECTION					= 512;
	level.iDFLAGS_PASSTHRU						= 1024;
}

SetupCallbacks()
{
	SetDefaultCallbacks();
	SetupDamageFlags();
}

SetDefaultCallbacks()
{
	level.callbackStartGameType		= maps\mp\gametypes\_coopmode::Callback_StartGameType;
	level.callbackPlayerConnect		= maps\mp\gametypes\_coopmode::Callback_PlayerConnect;
	level.callbackPlayerDisconnect	= maps\mp\gametypes\_coopmode::Callback_PlayerDisconnect;
	level.callbackPlayerDamage		= maps\mp\gametypes\_coopmode::Callback_PlayerDamage;
	level.callbackPlayerKilled		= maps\mp\gametypes\_coopmode::Callback_PlayerKilled;
	level.callbackPlayerLastStand	= maps\mp\gametypes\_coopmode::Callback_PlayerLastStand;
	level.callbackCodeEndGame		= maps\mp\gametypes\_coopmode::Callback_CodeEndGame;
}

callbackVoid()
{
}

/*================
Called when a gametype is not supported.

REQUIRED, not optional.  maps\mp\gametypes\_callbacksetup::AbortLevel() is
called from several sites in the SHARED script tree (_spawnlogic, _teams and
others).  A category _callbacksetup REPLACES the shared one wholesale, so
omitting this makes any shared module that reaches it a fatal COMPILE error,
not a runtime no-op (the same failure mode was measured on the zm copy when an
aitype preload dragged _spawnlogic in).

Divergence from the multiplayer version, deliberately: it does NOT
setdvar("g_gametype","dm").  Under this category the gametype script is chosen
by codol_gametype_policy (src/scr_vm_main.c), and rewriting the dvar to a
multiplayer gametype here would make the abort disagree with the mounted
zones and with what the client was told.
================*/
AbortLevel()
{
	println( "Aborting level - gametype is not supported (coop)" );

	level.callbackStartGameType		= ::callbackVoid;
	level.callbackPlayerConnect		= ::callbackVoid;
	level.callbackPlayerDisconnect	= ::callbackVoid;
	level.callbackPlayerDamage		= ::callbackVoid;
	level.callbackPlayerKilled		= ::callbackVoid;
	level.callbackPlayerLastStand	= ::callbackVoid;
	level.callbackCodeEndGame		= ::callbackVoid;

	exitLevel( false );
}
