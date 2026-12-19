// Clean-room ZM laststand, bleedout, revive, and solo quick-revive for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_laststand()
{
	level.zm_bleedout_time = 45.0;
	level.zm_revive_time = 3.0;
	level.zm_revive_radius_sq = 6400; // 80 units
}

player_laststand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	self endon( "disconnect" );
	if ( isDefined( self.zm_downed ) && self.zm_downed )
	{
		return;
	}
	self.zm_downed = true;
	self.downs = self.downs + 1;
	self.health = 100;
	self.zm_pre_laststand_weapon = self getCurrentWeapon();
	self allowSprint( false );
	self allowJump( false );

	pistol = zm_pick_mounted_weapon( level.zm_starter_pistols, "m9_mp" );
	self giveWeapon( pistol );
	self switchToWeapon( pistol );

	self iprintlnbold( "DOWNED! Hold out for a revive." );
	level notify( "zm_player_downed", self );

	// Solo quick-revive check.
	players = zm_get_players();
	if ( players.size <= 1 && isDefined( self.zm_perks ) && isDefined( self.zm_perks[ "specialty_quickrevive" ] ) && self.zm_perks[ "specialty_quickrevive" ] )
	{
		if ( !isDefined( self.zm_solo_revives_used ) )
		{
			self.zm_solo_revives_used = 0;
		}
		if ( self.zm_solo_revives_used < 3 )
		{
			self.zm_solo_revives_used = self.zm_solo_revives_used + 1;
			self.zm_perks[ "specialty_quickrevive" ] = false;
			self thread solo_self_revive();
			return;
		}
	}

	self thread bleedout_think();
}

solo_self_revive()
{
	self endon( "disconnect" );
	self endon( "zm_revived" );
	level endon( "game_ended" );
	self iprintln( "Quick Revive: reviving..." );
	wait 4.0;
	if ( isDefined( self.zm_downed ) && self.zm_downed )
	{
		self revive_player( self );
	}
}

bleedout_think()
{
	self endon( "disconnect" );
	self endon( "zm_revived" );
	level endon( "game_ended" );

	startTime = getTime();
	endTime = startTime + int( level.zm_bleedout_time * 1000 );
	reviveProgress = 0.0;
	reviver = undefined;

	while ( getTime() < endTime )
	{
		wait 0.05;
		if ( !isDefined( self.zm_downed ) || !self.zm_downed )
		{
			return;
		}
		// Check for any living teammate holding Use nearby.
		candidate = find_reviver( self );
		if ( isDefined( candidate ) )
		{
			reviver = candidate;
			reviveProgress = reviveProgress + 0.05;
			if ( reviveProgress >= level.zm_revive_time )
			{
				self revive_player( reviver );
				return;
			}
		}
		else
		{
			reviver = undefined;
			reviveProgress = 0.0;
		}
	}

	// Bled out.
	self.zm_downed = false;
	self.zm_bleedout_dead = true;
	self suicide();
}

find_reviver( downedPlayer )
{
	players = zm_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( p == downedPlayer )
		{
			continue;
		}
		if ( p useButtonPressed() && distanceSquared( p.origin, downedPlayer.origin ) <= level.zm_revive_radius_sq )
		{
			return p;
		}
	}
	return undefined;
}

revive_player( reviver )
{
	self.zm_downed = false;
	self notify( "zm_revived" );
	self allowSprint( true );
	self allowJump( true );
	maxHp = 100;
	if ( isDefined( self.zm_perks ) && isDefined( self.zm_perks[ "specialty_armorvest" ] ) && self.zm_perks[ "specialty_armorvest" ] )
	{
		maxHp = int( zm_get_var( "zombie_perk_juggernaut_health", 250 ) );
	}
	self.maxhealth = maxHp;
	self.health = maxHp;
	if ( isDefined( self.zm_pre_laststand_weapon ) && self hasWeapon( self.zm_pre_laststand_weapon ) )
	{
		self switchToWeapon( self.zm_pre_laststand_weapon );
	}
	if ( isDefined( reviver ) && reviver != self )
	{
		reviver.revives = reviver.revives + 1;
		reviver add_points( 100 );
		reviver iprintln( "Revived teammate (+100)" );
	}
}
