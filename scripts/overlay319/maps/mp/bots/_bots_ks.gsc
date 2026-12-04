#include maps\mp\bots\_bots_util;

// CoDOL 3.19 bot killstreak use.
// Activation goes through _killstreaks::codolActivateReward (the same wrapper
// the action-slot key uses), so the reward weapon, the busy lock and the
// lifecycle match a human press. Input contracts come from the handlers:
//   _airdrop.gsc    raises the marker weapon, waits for a grenade throw (->
//                   codol_botPressButtons FIRE)
//   _airstrike.gsc  waittill( "confirm_location", location, directionYaw )
//   _autosentry.gsc notifyOnPlayerCommand( "place_sentry", "+attack" )
//   _uav / _helicopter / _emp  instant handlers, no follow-up input

bot_ks_has_rewards()
{
	if ( !isDefined( self.pers ) || !isDefined( self.pers["killstreaks"] ) )
		return false;
	return self.pers["killstreaks"].size > 0;
}

bot_ks_is_airdrop( name )
{
	if ( name == "airdrop" )
		return true;
	if ( name == "airdrop_mega" )
		return true;
	if ( name == "airdrop_predator_missile" )
		return true;
	if ( name == "airdrop_sentry_minigun" )
		return true;
	if ( name == "airdrop_sam_turret" )
		return true;
	return false;
}

bot_ks_is_strike( name )
{
	if ( name == "airstrike" )
		return true;
	if ( name == "precision_airstrike" )
		return true;
	if ( name == "super_airstrike" )
		return true;
	if ( name == "harrier_airstrike" )
		return true;
	if ( name == "stealth_airstrike" )
		return true;
	if ( name == "mortar" )
		return true;
	if ( name == "mortar_mp" )
		return true;
	if ( name == "mortar_mp_pro" )
		return true;
	return false;
}

bot_ks_is_carry( name )
{
	if ( name == "sentry" )
		return true;
	if ( name == "sam_turret" )
		return true;
	if ( isSubStr( name, "sentry" ) )
		return true;
	return false;
}

// The newest reward is at index 0 (giveKillstreak prepends); use the oldest
// first so the queue drains instead of jamming on one undroppable reward.
bot_ks_pick_reward()
{
	last = self.pers["killstreaks"].size - 1;
	for ( i = last; i >= 0; i-- )
	{
		reward = self.pers["killstreaks"][i];
		if ( !isDefined( reward ) || !isDefined( reward.streakName ) )
			continue;
		if ( !isDefined( reward.kID ) )
			continue;
		// The airdrop marker cannot be read back from a server-side player
		// (getCurrentWeapon returns an invalid name after the switch), so its
		// use function always refuses; skip it instead of retrying forever.
		if ( isDefined( self.botKsSkipAirdrop ) && self.botKsSkipAirdrop && bot_ks_is_airdrop( reward.streakName ) )
			continue;
		// Same for a carried placeable whose placement the engine refused:
		// one attempt per life, so it cannot pin action slot 1 forever.
		if ( isDefined( self.botKsSkipCarry ) && self.botKsSkipCarry && bot_ks_is_carry( reward.streakName ) )
			continue;
		if ( isDefined( self.botKsRetryID ) && self.botKsRetryID == reward.kID &&
		     isDefined( self.botKsRetryUntil ) && getTime() < self.botKsRetryUntil )
			continue;
		return reward;
	}
	return undefined;
}

bot_ks_launcher()
{
	if ( self hasWeapon( "stinger_mp" ) )
		return "stinger_mp";
	if ( self hasWeapon( "at4_mp" ) )
		return "at4_mp";
	if ( self hasWeapon( "rpg_mp" ) )
		return "rpg_mp";
	return undefined;
}

bot_ks_air_cover()
{
	air = level.chopper;
	if ( !isDefined( air ) || !isDefined( air.health ) || air.health <= 0 )
	{
		// Drop a scripted air enemy once the aircraft is gone; never touch a
		// player target the native code acquired on its own.
		if ( isDefined( self.botKsAirTarget ) )
		{
			self clearScriptEnemy();
			self.botKsAirTarget = undefined;
		}
		return;
	}

	myTeam = self bot_side();
	if ( !isDefined( air.team ) || air.team == myTeam )
		return;

	if ( isDefined( self.botKsAirNext ) && getTime() < self.botKsAirNext )
		return;
	self.botKsAirNext = getTime() + 1500;

	// A live human target outranks the aircraft; native C already fights that.
	if ( isDefined( self codol_botKnownEnemy( 900 ) ) )
		return;

	launcher = self bot_ks_launcher();
	if ( isDefined( launcher ) )
	{
		self codol_botSelectWeapon( launcher );
		self setScriptEnemy( air );
		self.botKsAirTarget = air;
		self codol_botPressButtons( 1, 0.25 );
		if ( getDvarInt( "scr_codol_bot_goal_log" ) > 0 )
			codolPrintLn( "CoDOL bot counter-air: " + self.name + " " + launcher + " -> team " + air.team );
		return;
	}

	if ( isDefined( self codol_botKnownEnemy( 900 ) ) )
		return;

	spots = self bot_get_waypoints_in_radius( self.origin, 700, 0, 160 );
	for ( i = 0; i < spots.size; i++ )
	{
		if ( self bot_is_point_outdoors( spots[i] ) )
			continue;
		self bot_force_goal( spots[i], 80, "tactical", 8 );
		return;
	}
}

bot_ks_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	wait 3.0;

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() && isAlive( self ) )
		{
			self bot_ks_try();
			self bot_ks_air_cover();
		}
		wait ( 1.2 + randomFloat( 1.0 ) );
	}
}

bot_ks_try()
{
	if ( !bot_ks_has_rewards() )
		return;
	if ( isDefined( self.botKsNextTry ) && getTime() < self.botKsNextTry )
		return;
	self.botKsNextTry = getTime() + 3000;

	// Out of a firefight only: a reward used while the native combat move is
	// active fights the weapon switch and wastes the reward.
	if ( getDvarInt( "scr_codol_bot_ks_test" ) <= 0 && isDefined( self codol_botKnownEnemy( 1500 ) ) )
		return;

	reward = self bot_ks_pick_reward();
	if ( !isDefined( reward ) )
		return;

	name = reward.streakName;
	kID = reward.kID;
	category = "instant";
	if ( bot_ks_is_airdrop( name ) )
		category = "airdrop";
	else if ( bot_ks_is_strike( name ) )
		category = "strike";
	else if ( bot_ks_is_carry( name ) )
		category = "carry";

	if ( getDvarInt( "scr_codol_bot_goal_log" ) > 0 )
		codolPrintLn( "CoDOL bot killstreak: " + self.name + " " + name + " " + category );

	// Airdrops need the marker weapon held when tryUseAirdrop runs. The bot
	// command builder rewrites cmd.weapon every frame, so scripted
	// switchToWeapon() is overwritten before the use; codol_botSelectWeapon
	// sets g_botai[].weapon so the engine actually holsters the gun.
	if ( category == "airdrop" )
	{
		self maps\mp\killstreaks\_killstreaks::giveOwnedKillstreakItem( true );
		// _airdrop.gsc now owns the bot throw (native codol_botRewardThrow),
		// so this only starts the use and waits for the marker to be consumed.
		self thread maps\mp\killstreaks\_killstreaks::codolActivateReward( kID );
		wait 2.5;
		stillOwned = false;
		foreach ( r in self.pers["killstreaks"] )
			if ( isDefined( r ) && r.kID == kID )
				stillOwned = true;
		if ( stillOwned )
			self.botKsSkipAirdrop = true;
		return;
	}

	// Carried placeables activate through the same wrapper after the reward
	// weapon is granted; placement is the +attack command.
	if ( category == "carry" )
	{
		self maps\mp\killstreaks\_killstreaks::giveOwnedKillstreakItem( true );
		weapon = maps\mp\killstreaks\_killstreaks::getKillstreakWeapon( name );
		if ( isDefined( weapon ) )
			self codol_botSelectWeapon( weapon );
		self thread maps\mp\killstreaks\_killstreaks::codolActivateReward( kID );
		wait 1.2;
		self codol_botPressButtons( 1, 0.3 );
		// A refused placement (indoor, wall, slope) leaves the carry waiting
		// for +actionslot 4. A plain notify satisfies the same waittill, so
		// the bot never stays frozen holding the turret.
		wait 1.5;
		if ( isDefined( self.codolRewardActivationBusy ) && self.codolRewardActivationBusy )
			self notify( "cancel_sentry" );
		// The reward is only consumed when placement succeeds. Do not retry a
		// refused one on this life; it would hold action slot 1 and starve
		// every later reward, which is the user-visible "no new streaks".
		stillOwned = false;
		foreach ( r in self.pers["killstreaks"] )
			if ( isDefined( r ) && r.kID == kID )
				stillOwned = true;
		if ( stillOwned )
			self.botKsSkipCarry = true;
		return;
	}

	if ( category == "strike" )
	{
		target = undefined;
		enemies = self bot_get_enemies();
		if ( enemies.size > 0 )
			target = enemies[0].origin;
		if ( !isDefined( target ) && isDefined( level.mapCenter ) )
			target = level.mapCenter;
		if ( !isDefined( target ) )
			target = self.origin + anglesToForward( self.angles ) * 600;
		if ( !isDefined( target ) )
			return;
		self thread maps\mp\killstreaks\_killstreaks::codolActivateReward( kID );
		wait 1.6;
		self notify( "confirm_location", target, 0 );
		// A strike refused by its own handler stays owned; do not re-pick it
		// every think cycle while newer rewards wait behind it.
		self.botKsRetryID = kID;
		self.botKsRetryUntil = getTime() + 12000;
		return;
	}

	self thread maps\mp\killstreaks\_killstreaks::codolActivateReward( kID );
}

// Server-side action-slot publication, the only part of the Scaleform drawer
// a headless run can observe: slot -> reward -> kID after each earn/consume.
bot_ks_log_slots()
{
	slots = "";
	for ( slot = 1; slot <= 5; slot++ )
	{
		reward = self maps\mp\killstreaks\_killstreaks::codolRewardForSlot( slot );
		if ( isDefined( reward ) )
			slots = slots + slot + ":" + reward.streakName + "#" + reward.kID + " ";
	}
	codolPrintLn( "CoDOL bot slots: " + self.name + " [" + slots + "]" );
}

// Test hook: scr_codol_bot_ks_test 1 grants every category to each bot in
// order so a headless run can prove activation without a human client.
bot_ks_selftest()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	wait 4.0;

	// Counter-air test: give the subject a launcher so a friendly/enemy
	// helicopter split can prove the scripted air enemy path.
	if ( !self hasWeapon( "stinger_mp" ) )
	{
		self giveWeapon( "stinger_mp" );
		if ( self hasWeapon( "stinger_mp" ) )
			self setWeaponAmmoClip( "stinger_mp", 4 );
	}

	names = [];
	names[names.size] = "helicopter";
	names[names.size] = "uav";
	names[names.size] = "counter_uav";
	names[names.size] = "airdrop";
	names[names.size] = "precision_airstrike";
	names[names.size] = "sentry";

	// Earned rewards map to the class's selected slots 2-4; publish three so
	// the action-slot log exercises the same path a human earn uses.
	self.codolSelectedKillstreaks = [];
	self.codolSelectedKillstreaks[0] = names[0];
	self.codolSelectedKillstreaks[1] = names[1];
	self.codolSelectedKillstreaks[2] = names[2];

	for ( i = 0; i < names.size; i++ )
	{
		if ( !isAlive( self ) )
			return;
		maps\mp\killstreaks\_killstreaks::giveKillstreak( names[i], true, false );
		self maps\mp\killstreaks\_killstreaks::giveOwnedKillstreakItem( true );
		self bot_ks_log_slots();
		wait 7.0;
	}
}
