// Clean-room ZM score, battery energy, and hit feedback for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

init_hud()
{
	level.zm_round_hud_ready = true;
}

init_player_score()
{
	start = int( zm_get_var( "zombie_score_start_1p", 500 ) );
	self.score = start;
	self.score_total = start;
	self.old_score = start;
	self.kills = 0;
	self.deaths = 0;
	self.downs = 0;
	self.revives = 0;
	self.zombieenergy = 0;
	self.zm_perks = [];
	self.num_perks = 0;
	self.zm_barrier_reward = 0;
	self.zm_perks = [];
	if ( !isDefined( self.pers ) )
	{
		self.pers = [];
	}
	self.pers[ "score" ] = start;

	hud = newClientHudElem( self );
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center";
	hud.vertAlign = "middle";
	hud.x = -12;
	hud.y = -24;
	hud.alpha = 0;
	hud.hidewheninmenu = false;
	if ( isDefined( level.zm_hitmarker_shader ) )
	{
		hud setShader( level.zm_hitmarker_shader, 24, 48 );
	}
	self.zm_hitmarker = hud;
}

destroy_player_hud()
{
	if ( isDefined( self.zm_hitmarker ) )
	{
		self.zm_hitmarker destroy();
		self.zm_hitmarker = undefined;
	}
}

show_hitmarker( isKill )
{
	if ( !isDefined( self.zm_hitmarker ) )
	{
		return;
	}
	if ( isKill )
	{
		if ( isDefined( level.zm_killmarker_shader ) )
		{
			self.zm_hitmarker setShader( level.zm_killmarker_shader, 24, 48 );
		}
		self.zm_hitmarker.color = ( 1.0, 1.0, 1.0 );
	}
	else
	{
		if ( isDefined( level.zm_hitmarker_shader ) )
		{
			self.zm_hitmarker setShader( level.zm_hitmarker_shader, 24, 48 );
		}
		self.zm_hitmarker.color = ( 1.0, 1.0, 1.0 );
	}
	self.zm_hitmarker.alpha = 1.0;
	self.zm_hitmarker fadeOverTime( 0.25 );
	self.zm_hitmarker.alpha = 0;
}

add_points( amount )
{
	if ( !isDefined( amount ) || amount <= 0 )
	{
		return 0;
	}
	if ( !isDefined( self.score ) )
	{
		self.score = 0;
	}
	if ( !isDefined( self.score_total ) )
	{
		self.score_total = self.score;
	}
	mult = 1;
	if ( isDefined( level.zm_double_points_active ) && level.zm_double_points_active )
	{
		mult = 2;
	}
	delta = int( amount * mult );
	self.score = self.score + delta;
	self.score_total = self.score_total + delta;
	self.old_score = self.score;
	if ( isDefined( self.pers ) )
	{
		self.pers[ "score" ] = self.score;
	}
	return delta;
}

spend_points( cost )
{
	if ( !isDefined( self ) || !isPlayer( self ) || cost < 0 )
	{
		return false;
	}
	if ( !isDefined( self.score ) || self.score < cost )
	{
		return false;
	}
	self.score = self.score - cost;
	if ( self.score < 0 )
	{
		self.score = 0;
	}
	self.old_score = self.score;
	if ( isDefined( self.pers ) )
	{
		self.pers[ "score" ] = self.score;
	}
	self notify( "zm_spent_points", cost );
	return true;
}

init_energy()
{
	self.zombieenergy = 0;
}

add_energy( amount )
{
	if ( !isDefined( amount ) || amount <= 0 )
	{
		return;
	}
	if ( !isDefined( self.zombieenergy ) )
	{
		self.zombieenergy = 0;
	}
	cap = zm_battery_capacity();
	energy = self.zombieenergy + int( amount );
	if ( energy > cap )
	{
		energy = cap;
	}
	self.zombieenergy = energy;
}

spend_energy( amount )
{
	if ( !isDefined( amount ) || amount <= 0 )
	{
		return false;
	}
	if ( !isDefined( self.zombieenergy ) || self.zombieenergy < amount )
	{
		return false;
	}
	self.zombieenergy = self.zombieenergy - amount;
	return true;
}

combat_award_eligible( player )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return false;
	}
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return false;
	}
	if ( isAlive( player ) )
	{
		return true;
	}
	if ( isDefined( player.laststand ) && player.laststand &&
	     !( isDefined( player.zm_escaped ) && player.zm_escaped ) )
	{
		return true;
	}
	return false;
}

is_tesla_damage( weapon, mod )
{
	if ( isDefined( weapon ) && isSubStr( weapon, "tesla" ) )
	{
		return true;
	}
	if ( isDefined( mod ) && mod == "MOD_TESLA" )
	{
		return true;
	}
	return false;
}

add_damage_energy( amount, weapon, mod )
{
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	if ( !combat_award_eligible( self ) || is_tesla_damage( weapon, mod ) )
	{
		return;
	}
	if ( !isDefined( self.zombieenergy ) )
	{
		self.zombieenergy = 0;
	}
	self.zombieenergy = min( zm_battery_capacity(), self.zombieenergy + int( zm_battery_unit() / 100 ) );
}

add_kill_energy( weapon, mod )
{
	if ( isDefined( level.game_ended ) && level.game_ended )
	{
		return;
	}
	if ( !combat_award_eligible( self ) || is_tesla_damage( weapon, mod ) )
	{
		return;
	}
	if ( !isDefined( self.zombieenergy ) )
	{
		self.zombieenergy = 0;
	}
	self.zombieenergy = min( zm_battery_capacity(), self.zombieenergy + int( zm_battery_unit() / 50 ) );
}

set_round_hud_for_player()
{
	self setClientDvars(
		"ui_hud_round", "" + level.round_number,
		"ui_hud_round_goal", "" + level.zm_round_limit,
		"ui_hud_special_round", "0",
		"ui_hud_final_round", "0"
	);
}

update_round_hud()
{
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] set_round_hud_for_player();
	}
}
