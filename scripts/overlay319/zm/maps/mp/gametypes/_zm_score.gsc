// Clean-room ZM scoring, round/kill HUD, and damage feedback for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

init_hud()
{
	level.zm_round_hud = newHudElem();
	level.zm_round_hud.alignX = "left";
	level.zm_round_hud.alignY = "bottom";
	level.zm_round_hud.horzAlign = "left";
	level.zm_round_hud.vertAlign = "bottom";
	level.zm_round_hud.x = 18;
	level.zm_round_hud.y = -18;
	level.zm_round_hud.fontScale = 2.4;
	level.zm_round_hud.color = ( 0.85, 0.18, 0.12 );
	level.zm_round_hud.alpha = 0.95;
	level.zm_round_hud setValue( 1 );

	level.zm_alive_hud = newHudElem();
	level.zm_alive_hud.alignX = "left";
	level.zm_alive_hud.alignY = "bottom";
	level.zm_alive_hud.horzAlign = "left";
	level.zm_alive_hud.vertAlign = "bottom";
	level.zm_alive_hud.x = 76;
	level.zm_alive_hud.y = -20;
	level.zm_alive_hud.fontScale = 1.25;
	level.zm_alive_hud.color = ( 0.9, 0.9, 0.9 );
	level.zm_alive_hud.alpha = 0.85;
	level.zm_alive_hud setValue( 0 );
}

update_round_hud( roundNum, remaining )
{
	if ( isDefined( level.zm_round_hud ) )
	{
		level.zm_round_hud setValue( roundNum );
	}
	if ( isDefined( level.zm_alive_hud ) )
	{
		level.zm_alive_hud setValue( remaining );
	}
}

init_player_score()
{
	startScore = int( zm_get_var( "zombie_score_start", 500 ) );
	self.score = startScore;
	self.score_total = startScore;
	self.kills = 0;
	self.headshots = 0;
	self.downs = 0;
	self.revives = 0;
	self.pers["score"] = startScore;
	self.pers["kills"] = 0;

	destroy_player_hud();
	hud = newClientHudElem( self );
	hud.alignX = "right";
	hud.alignY = "bottom";
	hud.horzAlign = "right";
	hud.vertAlign = "bottom";
	hud.x = -24;
	hud.y = -48;
	hud.fontScale = 1.8;
	hud.color = ( 1.0, 0.92, 0.45 );
	hud.alpha = 0.95;
	hud setValue( self.score );
	self.zm_score_hud = hud;

	status = newClientHudElem( self );
	status.alignX = "center";
	status.alignY = "top";
	status.horzAlign = "center";
	status.vertAlign = "top";
	status.x = 0;
	status.y = 48;
	status.fontScale = 1.4;
	status.color = ( 1.0, 1.0, 1.0 );
	status.alpha = 0.0;
	self.zm_status_hud = status;

	hit = newClientHudElem( self );
	hit.alignX = "center";
	hit.alignY = "middle";
	hit.horzAlign = "center";
	hit.vertAlign = "middle";
	hit.x = 0;
	hit.y = 0;
	hit.alpha = 0;
	if ( isDefined( level.zm_hitmarker_shader ) )
	{
		hit setShader( level.zm_hitmarker_shader, 24, 24 );
	}
	self.zm_hit_hud = hit;
}

destroy_player_hud()
{
	if ( isDefined( self.zm_score_hud ) )
	{
		self.zm_score_hud destroy();
		self.zm_score_hud = undefined;
	}
	if ( isDefined( self.zm_status_hud ) )
	{
		self.zm_status_hud destroy();
		self.zm_status_hud = undefined;
	}
	if ( isDefined( self.zm_hit_hud ) )
	{
		self.zm_hit_hud destroy();
		self.zm_hit_hud = undefined;
	}
	if ( isDefined( self.zm_revive_hud ) )
	{
		self.zm_revive_hud destroy();
		self.zm_revive_hud = undefined;
	}
}

add_points( amount )
{
	if ( !isDefined( self ) || !isPlayer( self ) || amount <= 0 )
	{
		return;
	}
	mult = 1;
	if ( isDefined( level.zm_double_points_active ) && level.zm_double_points_active )
	{
		mult = 2;
	}
	delta = int( amount * mult );
	if ( !isDefined( self.score ) )
	{
		self.score = 0;
	}
	self.score = self.score + delta;
	self.score_total = self.score_total + delta;
	self.pers["score"] = self.score;
	if ( isDefined( self.zm_score_hud ) )
	{
		self.zm_score_hud setValue( self.score );
	}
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
	self.pers["score"] = self.score;
	if ( isDefined( self.zm_score_hud ) )
	{
		self.zm_score_hud setValue( self.score );
	}
	return true;
}

show_hitmarker( isKill )
{
	if ( !isDefined( self.zm_hit_hud ) || !isDefined( level.zm_hitmarker_shader ) )
	{
		return;
	}
	if ( isKill )
	{
		self.zm_hit_hud.color = ( 1.0, 0.2, 0.15 );
	}
	else
	{
		self.zm_hit_hud.color = ( 1.0, 1.0, 1.0 );
	}
	self.zm_hit_hud.alpha = 1.0;
	self.zm_hit_hud fadeOverTime( 0.2 );
	self.zm_hit_hud.alpha = 0.0;
}

pulse_round_banner( roundNum )
{
	if ( isDefined( level.zm_round_hud ) )
	{
		level.zm_round_hud setValue( roundNum );
		level.zm_round_hud fadeOverTime( 0.5 );
		level.zm_round_hud.color = ( 1.0, 1.0, 1.0 );
		wait 0.5;
		if ( isDefined( level.zm_round_hud ) )
		{
			level.zm_round_hud fadeOverTime( 0.6 );
			level.zm_round_hud.color = ( 0.85, 0.18, 0.12 );
		}
	}
}
