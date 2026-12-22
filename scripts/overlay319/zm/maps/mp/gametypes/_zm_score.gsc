// Clean-room ZM score, battery energy, and hit feedback for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

init_hud()
{
	precacheString( &"ZOMBIE_ROUNDS_REMAINING" );
	precacheString( &"ZOMBIE_INTEL_ITEMS_TO_GO" );
	precacheShader( "white" );
	level.zm_round_hud_ready = true;
	level thread cleanup_round_notice_on_end();
}

init_player_score()
{
	start = int( zm_get_var( "zombie_score_start_1p", 500 ) );
	self.score = start;
	self.score_total = start;
	self.old_score = start;
	self.kills = 0;
	self.headshots = 0;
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
	hud.x = 0;
	hud.y = 0;
	hud.alpha = 0;
	hud.archived = true;
	hud.hidewheninmenu = false;
	if ( isDefined( level.zm_hitmarker_shader ) )
	{
		hud setShader( level.zm_hitmarker_shader, 24, 48 );
	}
	self.zm_hitmarker = hud;

	wet = newClientHudElem( self );
	wet.horzAlign = "fullscreen";
	wet.vertAlign = "fullscreen";
	wet.x = 0;
	wet.y = 0;
	wet.alpha = 0;
	wet.color = ( 0.35, 0.65, 0.95 );
	wet.archived = false;
	wet.foreground = false;
	wet.hidewheninmenu = true;
	wet setShader( "white", 640, 480 );
	self.zm_wet_overlay = wet;
}

destroy_player_hud()
{
	if ( isDefined( self.zm_wet_overlay ) )
	{
		self.zm_wet_overlay destroy();
		self.zm_wet_overlay = undefined;
	}
	if ( isDefined( self.zm_bleedout_hud ) )
	{
		self.zm_bleedout_hud destroy();
		self.zm_bleedout_hud = undefined;
	}
	if ( isDefined( self.zm_hitmarker ) )
	{
		self.zm_hitmarker destroy();
		self.zm_hitmarker = undefined;
	}
	if ( isDefined( self.zm_score_popups ) )
	{
		for ( i = 0; i < self.zm_score_popups.size; i++ )
		{
			if ( isDefined( self.zm_score_popups[ i ] ) )
			{
				self.zm_score_popups[ i ] destroy();
			}
		}
		self.zm_score_popups = undefined;
	}
}

show_hitmarker( isKill, isHeadshot )
{
	if ( !isDefined( self.zm_hitmarker ) )
	{
		return;
	}
	head = isDefined( isHeadshot ) && isHeadshot;
	if ( isKill )
	{
		shader = "kill_feedback";
		if ( head )
		{
			shader = "kill_feedback_headshot";
		}
		self.zm_hitmarker setShader( shader, 24, 48 );
		self.zm_hitmarker.color = ( 1.0, 0.2, 0.2 );
	}
	else
	{
		shader = "damage_feedback";
		if ( head )
		{
			shader = "damage_feedback_headshot";
		}
		self.zm_hitmarker setShader( shader, 24, 48 );
		self.zm_hitmarker.color = ( 1.0, 1.0, 1.0 );
	}
	self.zm_hitmarker.alpha = 1.0;
	self.zm_hitmarker fadeOverTime( 0.45 );
	self.zm_hitmarker.alpha = 0;
	if ( isKill && head && soundExists( "mp_headshot" ) )
	{
		self playLocalSound( "mp_headshot" );
	}
	else if ( isKill && soundExists( "mp_hit_kill" ) )
	{
		self playLocalSound( "mp_hit_kill" );
	}
	else if ( soundExists( "MP_hit_alert" ) )
	{
		self playLocalSound( "MP_hit_alert" );
	}
}

show_score_popup( amount )
{
	if ( !isDefined( self ) || !isPlayer( self ) || !isDefined( amount ) || amount <= 0 )
	{
		return;
	}
	if ( !isDefined( self.zm_score_popups ) )
	{
		self.zm_score_popups = [];
		self.zm_score_popup_idx = 0;
	}
	idx = self.zm_score_popup_idx % 5;
	self.zm_score_popup_idx = self.zm_score_popup_idx + 1;
	if ( !isDefined( self.zm_score_popups[ idx ] ) )
	{
		hud = newClientHudElem( self );
		hud.alignX = "center";
		hud.alignY = "middle";
		hud.horzAlign = "center";
		hud.vertAlign = "middle";
		hud.font = "big";
		hud.fontScale = 1.2;
		hud.color = ( 0.25, 0.72, 1.0 );
		hud.glowColor = ( 0, 0, 0 );
		hud.glowAlpha = 0;
		hud.archived = true;
		hud.foreground = true;
		hud.hidewheninmenu = true;
		hud.alpha = 0;
		self.zm_score_popups[ idx ] = hud;
	}
	hud = self.zm_score_popups[ idx ];
	hud.x = 29;
	hud.y = -45 - idx * 14;
	hud.alpha = 1;
	hud setText( &"MP_PLUS", amount );
	hud fadeOverTime( 0.65 );
	hud.alpha = 0;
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
	if ( !isDefined( level.zm_score_since_drop ) )
	{
		level.zm_score_since_drop = 0;
	}
	level.zm_score_since_drop = level.zm_score_since_drop + delta;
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

remaining_intel_count()
{
	if ( !isDefined( level.zm_intel_items ) || level.zm_intel_items.size == 0 )
	{
		return 0;
	}
	left = 0;
	for ( i = 0; i < level.zm_intel_items.size; i++ )
	{
		item = level.zm_intel_items[ i ];
		if ( !isDefined( item.zm_intel_collected ) || !item.zm_intel_collected )
		{
			left = left + 1;
		}
	}
	return left;
}

make_round_notice_hud()
{
	hud = newHudElem();
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center";
	hud.vertAlign = "top";
	hud.x = 0;
	hud.y = 140;
	hud.font = "big";
	hud.fontScale = 1.6;
	hud.color = ( 0.2, 0.65, 1.0 );
	hud.glowColor = ( 0, 0, 0 );
	hud.glowAlpha = 0;
	hud.alpha = 0;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	return hud;
}

animate_round_notice( hud, hold_time )
{
	hud fadeOverTime( 0.35 );
	hud moveOverTime( 0.35 );
	hud.alpha = 1;
	hud.y = 128;
	wait( 0.35 + hold_time );
	hud fadeOverTime( 0.5 );
	hud moveOverTime( 0.5 );
	hud.alpha = 0;
	hud.y = 116;
	wait( 0.5 );
}

clear_round_notice()
{
	if ( isDefined( level.zm_round_notice ) )
	{
		level.zm_round_notice destroy();
	}
	level.zm_round_notice = undefined;
}

cleanup_round_notice_on_end()
{
	level waittill( "end_game" );
	clear_round_notice();
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] stopLocalSound( "mus_zombie_round_start" );
	}
}

show_round_notices()
{
	if ( level.game_ended || level.zm_round_limit < level.round_number )
	{
		return;
	}
	level notify( "zm_round_notice_replaced" );
	clear_round_notice();
	remaining = level.zm_round_limit - level.round_number + 1;
	players = zm_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] playLocalSound( "mus_zombie_round_start" );
	}
	level thread run_round_notice_sequence( remaining );
}

run_round_notice_sequence( remaining )
{
	level endon( "end_game" );
	level endon( "zm_round_notice_replaced" );

	hud = make_round_notice_hud();
	hud setText( &"ZOMBIE_ROUNDS_REMAINING", remaining );
	level.zm_round_notice = hud;
	animate_round_notice( hud, 3.5 );
	clear_round_notice();

	intel_left = remaining_intel_count();
	if ( intel_left <= 0 )
	{
		return;
	}
	wait( 0.4 );
	hud = make_round_notice_hud();
	hud setText( &"ZOMBIE_INTEL_ITEMS_TO_GO", intel_left );
	level.zm_round_notice = hud;
	animate_round_notice( hud, 3.5 );
	clear_round_notice();
}
