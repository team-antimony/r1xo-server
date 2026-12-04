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
		if ( isDefined( weapon ) && weapon != "none" )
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
	level endon( "game_ended" );

	self notify( "consumable_boost" );
	self endon( "consumable_boost" );

	duration = getDvarInt( "scr_consumableSeconds" );
	if ( duration <= 0 )
		duration = 10;

	if ( !isDefined( self.r1ConsumableBaseSpeed ) )
	{
		if ( isDefined( self.moveSpeedScaler ) )
			self.r1ConsumableBaseSpeed = self.moveSpeedScaler;
		else
			self.r1ConsumableBaseSpeed = 1.0;
	}

	self.moveSpeedScaler = self.r1ConsumableBaseSpeed * 1.10;
	self maps\mp\gametypes\_weapons::updateMoveSpeedScale( "primary" );
	self thread consumableCleanupOnDeath();

	wait duration;
	self consumableRestore();
}

consumableCleanupOnDeath()
{
	self endon( "disconnect" );
	self endon( "consumable_done" );
	self waittill( "death" );
	self.r1ConsumableBaseSpeed = undefined;
}

consumableRestore()
{
	self notify( "consumable_done" );
	if ( isDefined( self.r1ConsumableBaseSpeed ) )
	{
		self.moveSpeedScaler = self.r1ConsumableBaseSpeed;
		self.r1ConsumableBaseSpeed = undefined;
		if ( isAlive( self ) )
			self maps\mp\gametypes\_weapons::updateMoveSpeedScale( "primary" );
	}
}
