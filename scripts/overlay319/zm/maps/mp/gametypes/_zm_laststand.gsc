// Clean-room ZM downs, bleedout, revives, and solo quick-revive.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;
#include maps\mp\gametypes\_zm_score;

init_laststand()
{
	level.zm_laststand_ready = true;
}

player_is_in_laststand()
{
	return isDefined( self.laststand ) && self.laststand;
}

player_laststand()
{
	if ( self player_is_in_laststand() )
	{
		return;
	}
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	if ( !isDefined( self.downs ) )
	{
		self.downs = 0;
	}
	self.downs = self.downs + 1;
	zm_apply_down_penalty();
	self.laststand = true;
	self.zm_bled_out = false;
	self.health = 1;
	self.ignoreme = false;
	self setDontTarget( true );
	self disableOffhandWeapons();
	self allowAds( false );
	self setStance( "prone" );
	zm_laststand_store_weapons();
	self notify( "player_downed" );
	zm_laststand_start_mode();
}

zm_apply_down_penalty()
{
	if ( !isDefined( self.score ) )
	{
		self.score = 0;
	}
	lost = int( self.score * 0.05 );
	if ( lost > 0 )
	{
		lost = int( ( lost + 9 ) / 10 ) * 10;
		if ( lost > self.score )
		{
			lost = self.score;
		}
		self.score = self.score - lost;
		if ( isDefined( self.pers ) )
		{
			self.pers[ "score" ] = self.score;
		}
	}
	self.score_lost_when_downed = lost;
}

zm_laststand_store_weapons()
{
	self.zm_laststand_weapons = [];
	weapons = self getWeaponsListAll();
	if ( isDefined( weapons ) )
	{
		for ( i = 0; i < weapons.size; i++ )
		{
			w = weapons[ i ];
			if ( isDefined( w ) && w != "" && w != "none" )
			{
				self.zm_laststand_weapons[ self.zm_laststand_weapons.size ] = w;
			}
		}
	}
	self takeAllWeapons();
	pistol = self.zm_start_weapon;
	if ( !isDefined( pistol ) || !codol_isWeaponMounted( pistol ) )
	{
		pistol = "m9_mp";
	}
	if ( codol_isWeaponMounted( pistol ) )
	{
		self giveWeapon( pistol );
		self giveMaxAmmo( pistol );
		self switchToWeapon( pistol );
	}
}

zm_laststand_start_mode()
{
	players = zm_get_players();
	if ( players.size <= 1 )
	{
		hasRevive = isDefined( self.zm_perks ) && isDefined( self.zm_perks[ "specialty_quickrevive" ] ) && self.zm_perks[ "specialty_quickrevive" ];
		if ( hasRevive )
		{
			self iprintlnbold( "Solo Quick Revive is pulling you up..." );
			self thread solo_quick_revive();
			return;
		}
		self iprintlnbold( "You are down! Bleedout imminent." );
		self thread bleedout_think( 20.0 );
		return;
	}
	self iprintlnbold( "You are down! A teammate can revive you." );
	self thread bleedout_think( 45.0 );
	self thread teammate_revive_think();
}

solo_quick_revive()
{
	self endon( "player_revived" );
	self endon( "laststand_over" );
	self endon( "death" );
	self endon( "disconnect" );
	wait( 4.0 );
	if ( self player_is_in_laststand() && isAlive( self ) )
	{
		if ( isDefined( self.zm_perks ) )
		{
			self.zm_perks[ "specialty_quickrevive" ] = undefined;
		}
		if ( isDefined( self.num_perks ) && self.num_perks > 0 )
		{
			self.num_perks = self.num_perks - 1;
		}
		self notify( "player_revived", self );
		self revive_success( self );
	}
}

bleedout_think( delay )
{
	self endon( "player_revived" );
	self endon( "laststand_over" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );
	wait( delay );
	if ( !self player_is_in_laststand() )
	{
		return;
	}
	self notify( "bled_out" );
	self laststand_die();
}

laststand_die()
{
	if ( !self player_is_in_laststand() )
	{
		return;
	}
	self.laststand = false;
	self laststandrevive();

	// Penalize the remaining team for losing a player.
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( p == self || !zm_player_valid( p ) )
		{
			continue;
		}
		lost = int( p.score * 0.10 );
		if ( lost > 0 )
		{
			lost = int( ( lost + 9 ) / 10 ) * 10;
			if ( lost > p.score )
			{
				lost = p.score;
			}
			p.score = p.score - lost;
			if ( isDefined( p.pers ) )
			{
				p.pers[ "score" ] = p.score;
			}
		}
	}

	self.ignoreme = false;
	self setDontTarget( false );
	self.zm_bled_out = true;
	if ( !isDefined( self.deaths ) )
	{
		self.deaths = 0;
	}
	self.deaths = self.deaths + 1;
	self clear_laststand_perks();
	self suicide();
	level notify( "player_bled_out", self );
	level thread maps\mp\gametypes\_zombiemode::check_all_dead();
}

teammate_revive_think()
{
	self endon( "player_revived" );
	self endon( "laststand_over" );
	self endon( "death" );
	self endon( "disconnect" );
	progress = 0;
	for ( ;; )
	{
		wait( 0.1 );
		if ( !self player_is_in_laststand() )
		{
			return;
		}
		players = zm_get_valid_players();
		reviver = undefined;
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( p == self )
			{
				continue;
			}
			if ( distanceSquared( p.origin, self.origin ) > 8100 )
			{
				continue;
			}
			if ( !p useButtonPressed() )
			{
				continue;
			}
			reviver = p;
			break;
		}
		if ( !isDefined( reviver ) )
		{
			progress = 0;
			continue;
		}
		progress = progress + 0.1;
		needed = 3.0;
		if ( isDefined( reviver.zm_perks ) && isDefined( reviver.zm_perks[ "specialty_quickrevive" ] ) && reviver.zm_perks[ "specialty_quickrevive" ] )
		{
			needed = 1.5;
		}
		if ( progress >= needed )
		{
			self revive_success( reviver );
			return;
		}
	}
}

revive_success( reviver )
{
	if ( !self player_is_in_laststand() )
	{
		return;
	}
	self.laststand = false;
	self.zm_bled_out = false;
	self.ignoreme = false;
	self setDontTarget( false );
	self laststandrevive();
	self.health = self.maxhealth;
	if ( isDefined( self.zm_laststand_weapons ) )
	{
		for ( i = 0; i < self.zm_laststand_weapons.size; i++ )
		{
			w = self.zm_laststand_weapons[ i ];
			if ( isDefined( w ) && codol_isWeaponMounted( w ) )
			{
				self giveWeapon( w );
				self giveMaxAmmo( w );
			}
		}
		self.zm_laststand_weapons = undefined;
	}
	self enableOffhandWeapons();
	self allowAds( true );
	self setStance( "stand" );

	if ( isDefined( reviver ) && reviver != self )
	{
		pts = 0;
		if ( isDefined( self.score_lost_when_downed ) )
		{
			pts = self.score_lost_when_downed;
		}
		reviver maps\mp\gametypes\_zm_score::add_points( pts * 2 );
		if ( !isDefined( reviver.revives ) )
		{
			reviver.revives = 0;
		}
		reviver.revives = reviver.revives + 1;
		self.score_lost_when_downed = 0;
		reviver iprintlnbold( "Revived " + self.name );
	}
	else
	{
		self iprintlnbold( "You are back up!" );
	}
	self notify( "player_revived", reviver );
	self notify( "laststand_over" );
}

clear_laststand_perks()
{
	if ( isDefined( self.zm_perks ) )
	{
		if ( isDefined( self.zm_perks[ "specialty_armorvest" ] ) && self.zm_perks[ "specialty_armorvest" ] )
		{
			self.maxhealth = 100;
			self.health = 100;
		}
		if ( isDefined( self.zm_perks[ "specialty_fastreload" ] ) && self.zm_perks[ "specialty_fastreload" ] )
		{
			self setAbilityModifierValue( "modReloadSpeedScale", 1 );
		}
		if ( isDefined( self.zm_perks[ "specialty_rof" ] ) && self.zm_perks[ "specialty_rof" ] )
		{
			self setAbilityModifierValue( "modRateOfFire", 1 );
		}
	}
	self.zm_perks = [];
	self.num_perks = 0;
	self.zm_barrier_reward = 0;
}
