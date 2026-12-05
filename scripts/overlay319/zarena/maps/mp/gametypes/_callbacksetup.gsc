// zarena asset-category callback setup.
//
// This file shadows scripts/codol/maps/mp/gametypes/_callbacksetup.gsc for a
// zarena match only. Scr_ReadFile searches scripts/codol/<category>/ ahead of
// scripts/codol/ (src/codol/script/codol_script_source.c), and the engine binds
// its six mandatory labels by the same module name for every category
// (src/scr_vm_main.c, GScr_LoadGameTypeScript), so the module name is all that
// is shared -- the file the VM compiles is this one.
//
// It exists because the multiplayer _callbacksetup's SetDefaultCallbacks names
// maps\mp\gametypes\_gamelogic, \_playerlogic, \_damage and \_hostmigration as
// function pointers. A GSC function reference is a compile-time dependency, so
// merely loading that file compiles the entire multiplayer gametype chain --
// the chain that precaches multiplayer-only xmodels a zarena match never
// mounts. Nothing here names a multiplayer module, so nothing multiplayer is
// compiled.
//
// Shape follows the zm category callbacksetup, which follows vendor/iw4's
// maps/mp/gametypes/_callbacksetup.gsc. The two callbacks IW4 registers that
// the engine does not demand (CodeCallback_PlayerMigrated,
// CodeCallback_HostMigration) are omitted because this server has no host
// migration, and CodeCallback_ScriptCommand is omitted exactly as IW4 omits it
// (loaded with errorIfMissing=0, scr_vm_main.c).

/*================
Called by code after the level's main script function has run.
================*/
CodeCallback_StartGameType()
{
	// If the gametype has not been started, run the startup
	if ( !isDefined( level.zarena_gametypestarted ) || !level.zarena_gametypestarted )
	{
		[[ level.callbackStartGameType ]]();

		level.zarena_gametypestarted = true;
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
Arena actor damage is synchronous. Native still owns health, hit feedback
and the death notify consumed by the arena's score watcher.
================*/
CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	self maps\mp\gametypes\_zarena::CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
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
Zarena exposes the downed state through the same revive HUD family as zm
(ZARENA_TEAMMATE_DIED / ZARENA_REVIVE_THEM localization keys).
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
	self endon( "disconnect" );
	[[ level.callbackCodeEndGame ]]();
}

/*================
Damage flags used in the playerDamage callback. Code-defined values; identical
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
	level.callbackStartGameType		= maps\mp\gametypes\_zarena::Callback_StartGameType;
	level.callbackPlayerConnect		= maps\mp\gametypes\_zarena::Callback_PlayerConnect;
	level.callbackPlayerDisconnect	= maps\mp\gametypes\_zarena::Callback_PlayerDisconnect;
	level.callbackPlayerDamage		= maps\mp\gametypes\_zarena::Callback_PlayerDamage;
	level.callbackPlayerKilled		= maps\mp\gametypes\_zarena::Callback_PlayerKilled;
	level.callbackPlayerLastStand	= maps\mp\gametypes\_zarena::Callback_PlayerLastStand;
	level.callbackCodeEndGame		= maps\mp\gametypes\_zarena::Callback_CodeEndGame;
}

callbackVoid()
{
}

/*================
Called when a gametype is not supported.

REQUIRED, not optional. maps\mp\gametypes\_callbacksetup::AbortLevel() is
called from nine sites in the SHARED script tree (_spawnlogic, _teams and
others). A category _callbacksetup REPLACES the shared one wholesale, so
omitting this makes any shared module that reaches it a fatal COMPILE error --
"unknown function", Sys_Error, dead server -- not a runtime no-op. Measured for
the zm category the same way (zm/maps/mp/gametypes/_callbacksetup.gsc).

Divergence from the multiplayer version, deliberately: it does NOT
setdvar("g_gametype","dm"). Under this category the gametype script is picked
by codol_gametype_policy (src/scr_vm_main.c), and rewriting the dvar to a
multiplayer gametype here would only make the abort disagree with the mounted
zones and with what the client was told.
================*/
AbortLevel()
{
	println( "Aborting level - gametype is not supported (zarena)" );

	level.callbackStartGameType		= ::callbackVoid;
	level.callbackPlayerConnect		= ::callbackVoid;
	level.callbackPlayerDisconnect	= ::callbackVoid;
	level.callbackPlayerDamage		= ::callbackVoid;
	level.callbackPlayerKilled		= ::callbackVoid;
	level.callbackPlayerLastStand	= ::callbackVoid;
	level.callbackActorDamage		= ::callbackVoid;
	level.callbackActorKilled		= ::callbackVoid;
	level.callbackCodeEndGame		= ::callbackVoid;

	exitLevel( false );
}
