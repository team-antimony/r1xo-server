// Clean-room zombie traversal/jump animation script driven by node_negotiation links.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main( begin_origin, begin_angles, end_origin, animscript )
{
	self endon( "killanimscript" );
	self endon( "death" );

	if ( !isDefined( begin_origin ) )
	{
		return;
	}
	self.allowpain = false;
	if ( isDefined( begin_angles ) )
	{
		self orientmode( "face angle", begin_angles[ 1 ], 1 );
	}
	clip = self pick_traverse_clip( begin_origin, end_origin, animscript );
	if ( !isDefined( clip ) )
	{
		self.allowpain = true;
		return;
	}
	rate = 1.0;
	if ( isDefined( self.animplaybackrate ) )
	{
		rate = self.animplaybackrate;
	}
	self animmode( "nogravity" );
	self animmode( "noclip" );
	self setFlaggedAnimKnobAllRestart( "traverseanim", clip, %body, 1, 0.2, rate );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 1.0;
	}
	self zombie_note_pump_for_time( len, "traverseanim", undefined );
	self animmode( "gravity" );
	self.allowpain = true;
	self blend_out_of_traverse( rate );
}

blend_out_of_traverse( rate )
{
	group = "walk";
	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		group = "crawl";
	}
	else if ( isDefined( self.zombie_move_speed ) && ( self.zombie_move_speed == "run" || self.zombie_move_speed == "sprint" ) )
	{
		group = self.zombie_move_speed;
	}
	afterClip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
	if ( isDefined( afterClip ) )
	{
		self setFlaggedAnimKnobAll( "walkanim", afterClip, %body, 1, 0.2, rate );
	}
}

pick_traverse_clip( begin_origin, end_origin, animscript )
{
	crawl = isDefined( self.has_legs ) && !self.has_legs;
	if ( isDefined( animscript ) && animscript != "" )
	{
		named = pick_named_traverse( animscript, crawl );
		if ( isDefined( named ) )
		{
			return named;
		}
	}
	if ( isDefined( end_origin ) )
	{
		dz = begin_origin[ 2 ] - end_origin[ 2 ];
		if ( dz >= 36 )
		{
			dropClip = pick_jump_down_clip( dz, crawl );
			if ( isDefined( dropClip ) )
			{
				return dropClip;
			}
		}
	}
	if ( crawl )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "traverse_crawl" );
	}
	return self pick_window_traverse_clip();
}

pick_named_traverse( animscript, crawl )
{
	if ( animscript == "zombie_jump_up_to_climb" )
	{
		if ( crawl )
		{
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_up_climb" );
		}
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_up_climb" );
	}
	if ( animscript == "zombie_jump_down_72" )
	{
		return pick_jump_down_clip( 72, crawl );
	}
	if ( animscript == "zombie_jump_down_96" )
	{
		return pick_jump_down_clip( 96, crawl );
	}
	if ( animscript == "zombie_jump_down_127" )
	{
		return pick_jump_down_clip( 127, crawl );
	}
	if ( animscript == "zombie_jump_down_184" )
	{
		return pick_jump_down_clip( 184, crawl );
	}
	if ( animscript == "zombie_jump_down_190" )
	{
		return pick_jump_down_clip( 190, crawl );
	}
	if ( animscript == "zombie_mantle_over_40" )
	{
		if ( crawl )
		{
			return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "traverse_crawl" );
		}
		return self pick_window_traverse_clip();
	}
	return undefined;
}

pick_crawl_jump_down( dz )
{
	if ( dz >= 260 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_down_286" );
	}
	if ( dz >= 210 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_down_240" );
	}
	if ( dz >= 186 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_down_189" );
	}
	if ( dz >= 150 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_down_184" );
	}
	if ( dz >= 110 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_down_127" );
	}
	if ( dz >= 84 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_down_97" );
	}
	return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "crawl_jump_down_72" );
}

pick_jump_down_clip( dz, crawl )
{
	if ( crawl )
	{
		return pick_crawl_jump_down( dz );
	}
	if ( dz >= 260 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_286" );
	}
	if ( dz >= 210 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_240" );
	}
	if ( dz >= 187 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_190" );
	}
	if ( dz >= 150 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_184" );
	}
	if ( dz >= 123 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_127" );
	}
	if ( dz >= 108 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_120" );
	}
	if ( dz >= 84 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_96" );
	}
	if ( dz >= 56 )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_72" );
	}
	return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jump_down_40" );
}

pick_window_traverse_clip()
{
	speed = "walk";
	if ( isDefined( self.zombie_move_speed ) )
	{
		speed = self.zombie_move_speed;
	}
	group = "traverse_walk";
	if ( speed == "run" )
	{
		group = "traverse_run";
	}
	else if ( speed == "sprint" )
	{
		group = "traverse_sprint";
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "traverse_walk" );
	}
	return clip;
}
