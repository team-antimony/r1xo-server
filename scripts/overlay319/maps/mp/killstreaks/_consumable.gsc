// Consumable (3.19 catalogue row 27 "consumable", activation weapon killstreak_consumable_mp).
// Restores full health, refills reserve ammunition on primary/secondary weapons, and applies
// a brief tactical speed boost (scr_consumableSeconds, default 10s).
#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	setDvarIfUninitialized( "scr_consumableSeconds", 10 );
	level.killstreakFuncs["consumable"] = ::useConsumable;
}

useConsumable( lifeId )
{
	if ( !isAlive( self ) || level.gameEnded )
		return false;

	if ( isDefined( self.maxhealth ) && self.health < self.maxhealth )
		self.health = self.maxhealth;

	primaries = self getWeaponsListPrimaries();
	foreach ( weapon in primaries )
	{
		if ( !isDefined( weapon ) || weapon == "none" )
			continue;
		if ( isKillstreakWeapon( weapon ) || ( isDefined( level.killstreakWeapons ) && isDefined( level.killstreakWeapons[weapon] ) ) )
			continue;
		self giveMaxAmmo( weapon );
	}

	self playLocalSound( "scavenger_pack_pickup" );
	self thread consumableBoost();
	return true;
}

consumableBoost()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "joined_team" );
	self endon( "joined_spectators" );
	level endon( "game_ended" );

	self notify( "consumable_boost" );
	self endon( "consumable_boost" );

	duration = getDvarInt( "scr_consumableSeconds" );
	if ( duration <= 0 )
		duration = 10;

	if ( !isDefined( self.r1ConsumableAppliedSpeed ) || !self.r1ConsumableAppliedSpeed )
	{
		if ( !isDefined( self.moveSpeedScaler ) )
			self.moveSpeedScaler = 1.0;
		self.moveSpeedScaler *= 1.10;
		self.r1ConsumableAppliedSpeed = true;
		self maps\mp\gametypes\_weapons::updateMoveSpeedScale( self getCurrentWeapon() );
	}

	self thread consumableCleanupOnDeath();
	self thread consumableGameEndCleanup();

	wait duration;
	self consumableRestore();
}

consumableCleanupOnDeath()
{
	self notify( "consumable_cleanup" );
	self endon( "consumable_cleanup" );
	self endon( "disconnect" );
	self endon( "consumable_done" );
	self waittill_any( "death", "joined_team", "joined_spectators" );
	self consumableRestore();
}

consumableGameEndCleanup()
{
	self notify( "consumable_game_end" );
	self endon( "consumable_game_end" );
	self endon( "disconnect" );
	self endon( "consumable_done" );
	level waittill( "game_ended" );
	self consumableRestore();
}

consumableRestore()
{
	self notify( "consumable_done" );
	if ( isDefined( self.r1ConsumableAppliedSpeed ) && self.r1ConsumableAppliedSpeed )
	{
		self.r1ConsumableAppliedSpeed = undefined;
		if ( isDefined( self.moveSpeedScaler ) )
			self.moveSpeedScaler = self.moveSpeedScaler / 1.10;
		else
			self.moveSpeedScaler = 1.0;
		if ( isAlive( self ) )
			self maps\mp\gametypes\_weapons::updateMoveSpeedScale( self getCurrentWeapon() );
	}
}
