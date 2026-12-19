// zm asset-category callback setup.
//
// This file shadows scripts/codol/maps/mp/gametypes/_callbacksetup.gsc for a zm
// match only.  Scr_ReadFile searches scripts/codol/<category>/ ahead of
// scripts/codol/ (src/codol/script/codol_script_source.c), and the engine binds
// its six mandatory labels by the same module name for every category
// (src/scr_vm_main.c:1303-1312, GScr_LoadGameTypeScript), so the module name is
// all that is shared -- the file the VM compiles is this one.
//
// It exists because the multiplayer _callbacksetup's SetDefaultCallbacks names
// maps\mp\gametypes\_gamelogic, \_playerlogic, \_damage and \_hostmigration as
// function pointers.  A GSC function reference is a compile-time dependency, so
// merely loading that file compiles the entire multiplayer gametype chain -- the
// chain that precached the killstreak xmodels C1 then reported as "not in any
// mounted zone" under zm, because those assets live in common_gametype_mp and a
// zm match mounts common_gametype_zm instead.  Nothing here names a multiplayer
// module, so nothing multiplayer is compiled.
//
// Shape follows vendor/iw4/maps/mp/gametypes/_callbacksetup.gsc; the two
// callbacks IW4 registers that the engine does not demand
// (CodeCallback_PlayerMigrated, CodeCallback_HostMigration) are omitted because
// this server has no host migration, and CodeCallback_ScriptCommand is omitted
// exactly as IW4 omits it (loaded with errorIfMissing=0, scr_vm_main.c:1312).

/*================
Called by code after the level's main script function has run.
================*/
CodeCallback_StartGameType()
{
	// If the gametype has not been started, run the startup
	if ( !isDefined( level.gametypestarted ) || !level.gametypestarted )
	{
		maps\mp\gametypes\_zombiemode_weap_eel::init();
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
Zombies calls this the "downed" state; C1 already replaces the scoreboard's
deaths column with MPUI_REVIVES under gametype zm
(docs/CODOL_SCOREBOARD_CONTRACT.md, alpha0022/docs/zombies_mode.md:1088-1148).
================*/
CodeCallback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	[[ level.callbackPlayerLastStand ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

/*================
Called before actor health and damage feedback are updated.
ZM uses raw bullet damage and fixed head/limb multipliers; the native dispatcher
skips the weapon/player location multiplier for this mode.
================*/
CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	iDamage = maps\mp\gametypes\_zombiemode_melee::box_bowie_damage( eAttacker, iDamage, sMeansOfDeath );
	// MP EMP definitions supply a jammer blast that reaches actors as 1 damage.
	// Restore ZM's 864-point pulse once, before the existing combat modifiers.
	if ( sMeansOfDeath == "MOD_GRENADE_SPLASH" &&
	     ( sWeapon == "emp_grenade_mp" || sWeapon == "emp_grenade_silver_mp" ||
	       sWeapon == "emp_grenade_bluing_mp" ) )
		iDamage = 864;

	// Original pve1 "诸神" two-piece explosive reward. Resolve a projectile
	// owner as well as a direct player attacker before modifying actor damage.
	set_attacker = eAttacker;
	if ( !isPlayer( set_attacker ) && isDefined( set_attacker ) &&
	     isDefined( set_attacker.owner ) && isPlayer( set_attacker.owner ) )
		set_attacker = set_attacker.owner;
	if ( isDefined( set_attacker ) && isPlayer( set_attacker ) &&
	     isDefined( set_attacker.zm_pve_set_count ) && set_attacker.zm_pve_set_count >= 2 &&
	     ( sMeansOfDeath == "MOD_EXPLOSIVE" || sMeansOfDeath == "MOD_GRENADE" ||
	       sMeansOfDeath == "MOD_GRENADE_SPLASH" || sMeansOfDeath == "MOD_PROJECTILE_SPLASH" ) )
		iDamage = int( iDamage * 1.25 );
	bullet = sMeansOfDeath == "MOD_RIFLE_BULLET" || sMeansOfDeath == "MOD_PISTOL_BULLET" ||
		sMeansOfDeath == "MOD_HEAD_SHOT";
	if ( bullet && ( sHitLoc == "head" || sHitLoc == "helmet" ) )
	{
		iDamage = int( iDamage * 1.2 );
		// The retained actor damage notify has no hit location. Preserve it
		// in the MOD for per-hit HUD feedback, including nonlethal shots.
		sMeansOfDeath = "MOD_HEAD_SHOT";
	}
	else if ( bullet )
	{
		switch ( sHitLoc )
		{
		case "right_arm_upper": case "left_arm_upper":
		case "right_arm_lower": case "left_arm_lower":
		case "right_hand": case "left_hand":
		case "right_leg_upper": case "left_leg_upper":
		case "right_leg_lower": case "left_leg_lower":
		case "right_foot": case "left_foot":
			iDamage = int( iDamage * 0.7 );
			break;
		}
	}
	// Capture the committed bullet's source before a fatal hit can retire it.
	eel_hit = maps\mp\gametypes\_zombiemode_weap_eel::is_eel_bullet( eAttacker, sWeapon, sMeansOfDeath );
	eel_origin = ( 0, 0, 0 );
	eel_source_number = -1;
	eel_damage = 0;
	if ( eel_hit )
	{
		eel_origin = self.origin + ( 0, 0, 40 );
		eel_source_number = self getEntityNumber();
		eel_damage = iDamage;
	}
	// Keep derived chain inputs unboosted; each committed hit receives this once.
	iDamage = maps\mp\gametypes\_zombiemode_upgrade::scale_damage( iDamage, sWeapon );
	iDamage = self maps\mp\gametypes\_zombiemode_laststand::rampage_damage( set_attacker, iDamage );
	iDamage = self maps\mp\gametypes\_zombiemode_powerups::insta_kill_damage( eAttacker, iDamage, sWeapon, sMeansOfDeath );
	self maps\mp\gametypes\_zombiemode_score::add_damage_energy( eAttacker, iDamage, sWeapon, sMeansOfDeath );
	// A replacement death must not first eject a head/limb or its blue sever FX.
	cosmetic_death = iDamage >= self.health &&
		common_scripts\_codol_weapon_killfx::replaces_corpse( sWeapon, sMeansOfDeath );
	if ( !cosmetic_death )
		self maps\mp\gametypes\_zombiemode_hitfx::damage( iDamage, sMeansOfDeath, sWeapon, sHitLoc, vDir );
	// Preserve this hit before native death; undefined clears any earlier hit point.
	self.codol_weapon_killfx_hit_point = vPoint;
	// The native actor callback uses vec3_origin when no impact point exists.
	if ( isDefined( vPoint ) && vPoint == ( 0, 0, 0 ) ) self.codol_weapon_killfx_hit_point = undefined;
	self finishActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
	self.codol_weapon_killfx_hit_point = undefined;
	// Native per-actor callback (codol_setDamageCallback): run after health loss
	// so lethal popups, hit feedback and enrage see the post-hit state.
	self maps\mp\gametypes\_zombiemode_spawner::zombie_hit_feedback(
		iDamage, set_attacker, vDir, vPoint, sMeansOfDeath, "", "", sHitLoc, iDFlags, sWeapon );
	if ( eel_hit )
		level thread maps\mp\gametypes\_zombiemode_weap_eel::try_chain(
			eAttacker, sWeapon, eel_damage, eel_origin, eel_source_number );
}

/*================
Called when an actor has been killed.  self is the actor.
T5 MP _callbacksetup.gsc CodeCallback_ActorKilled; the engine hands it the
killing hit's means of death, weapon and HIT LOCATION
(codol_actor_lifecycle.cpp ActorKilledCallback).  The actor "damage" notify
carries no hit location (its partName is empty for actors); the damage callback
preserves bullet headshots as MOD_HEAD_SHOT for the per-hit feedback.
================*/
CodeCallback_ActorKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	killfx_hit_point = self.codol_weapon_killfx_hit_point;
	[[ level.callbackActorKilled ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset );
	self maps\mp\gametypes\_zombiemode_weapon_killfx::killed( sWeapon, sMeansOfDeath, killfx_hit_point );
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
	level.callbackStartGameType		= maps\mp\gametypes\_zombiemode::Callback_StartGameType;
	level.callbackPlayerConnect		= maps\mp\gametypes\_zombiemode::Callback_PlayerConnect;
	level.callbackPlayerDisconnect	= maps\mp\gametypes\_zombiemode::Callback_PlayerDisconnect;
	level.callbackPlayerDamage		= maps\mp\gametypes\_zombiemode::Callback_PlayerDamage;
	level.callbackPlayerKilled		= maps\mp\gametypes\_zombiemode::Callback_PlayerKilled;
	level.callbackPlayerLastStand	= maps\mp\gametypes\_zombiemode::Callback_PlayerLastStand;
	level.callbackCodeEndGame		= maps\mp\gametypes\_zombiemode::Callback_CodeEndGame;
	level.callbackActorKilled		= maps\mp\gametypes\_zombiemode_challenges::Callback_ActorKilled;
}

callbackVoid()
{
}

/*================
Called when a gametype is not supported.

REQUIRED, not optional.  maps\mp\gametypes\_callbacksetup::AbortLevel() is
called from nine sites in the SHARED script tree (_spawnlogic, _teams and
others).  A category _callbacksetup REPLACES the shared one wholesale, so
omitting this makes any shared module that reaches it a fatal COMPILE error --
"unknown function", Sys_Error, dead server -- not a runtime no-op.  MEASURED
2026-09-20: a zombies match died exactly that way at Game Initialization once
the dog aitype preload dragged _spawnlogic in.

Divergence from the multiplayer version, deliberately: it does NOT
setdvar("g_gametype","dm").  Under this category the gametype script is forced
by codol_gametype_policy (src/scr_vm_main.c), and rewriting the dvar to a
multiplayer gametype here would only make the abort disagree with the mounted
zones and with what the client was told.
================*/
AbortLevel()
{
	println( "Aborting level - gametype is not supported (zm)" );

	level.callbackStartGameType		= ::callbackVoid;
	level.callbackPlayerConnect		= ::callbackVoid;
	level.callbackPlayerDisconnect	= ::callbackVoid;
	level.callbackPlayerDamage		= ::callbackVoid;
	level.callbackPlayerKilled		= ::callbackVoid;
	level.callbackPlayerLastStand	= ::callbackVoid;
	level.callbackCodeEndGame		= ::callbackVoid;

	exitLevel( false );
}
