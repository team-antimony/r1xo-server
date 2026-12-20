// Clean-room zombie traversal/jump animation script.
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
	if ( isDefined( begin_angles ) )
	{
		self orientmode( "face angle", begin_angles[ 1 ], 1 );
	}

	clip = self pick_traverse_clip();
	if ( !isDefined( clip ) )
	{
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
	if ( len <= 0 )
	{
		len = 1.0;
	}
	self zombie_note_pump_for_time( len, "traverseanim", undefined );
	self animmode( "gravity" );
	// Immediately blend back into a walk clip so actors never snap to T-pose exiting windows.
	afterClip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "walk" );
	if ( isDefined( afterClip ) )
	{
		self setFlaggedAnimKnobAll( "walkanim", afterClip, %body, 1, 0.2, rate );
	}
}

pick_traverse_clip()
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
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "walk" );
	}
	return clip;
}
