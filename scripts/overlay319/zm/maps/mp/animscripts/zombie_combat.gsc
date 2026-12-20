// Clean-room zombie combat / melee animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	for ( ;; )
	{
		if ( !isDefined( self.enemy ) || !isAlive( self.enemy ) )
		{
			wait( 0.05 );
			continue;
		}
		self.safetochangescript = false;
		self orientmode( "face enemy" );
		self animmode( "zonly_physics" );

		clip = self zombie_attack_clip();
		if ( isDefined( clip ) )
		{
			rate = 1.0;
			if ( isDefined( self.animplaybackrate ) )
			{
				rate = self.animplaybackrate;
			}
			self setFlaggedAnimKnobAllRestart( "meleeanim", clip, %body, 1, 0.2, rate );
			self zombie_melee_wait( clip, rate );
		}
		else
		{
			wait( 0.1 );
		}

		self.safetochangescript = true;
		self animmode( "normal" );
		wait( 0.05 );
	}
}

zombie_attack_clip()
{
	speed = "walk";
	if ( isDefined( self.zombie_move_speed ) )
	{
		speed = self.zombie_move_speed;
	}
	group = "attack_walk";
	if ( speed == "run" )
	{
		group = "attack_run";
	}
	else if ( speed != "walk" )
	{
		group = "attack_stand";
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_stand" );
	}
	return clip;
}

zombie_melee_wait( clip, rate )
{
	maxLen = getAnimLength( clip );
	if ( !isDefined( maxLen ) || maxLen <= 0.1 )
	{
		maxLen = 0.8;
	}
	if ( isDefined( rate ) && rate > 0.1 )
	{
		maxLen = maxLen / rate;
	}
	if ( maxLen > 1.5 )
	{
		maxLen = 1.5;
	}
	state = spawnStruct();
	state.hit_done = false;
	state.done = false;
	self thread zombie_melee_notes( state );
	self thread zombie_melee_timeout( state, maxLen );
	while ( !state.done )
	{
		wait( 0.05 );
	}
	state notify( "stop_melee_wait" );
	// Ensure clips lacking a "fire" notetrack still land point-blank melee hits.
	if ( !state.hit_done )
	{
		self zombie_try_hit();
	}
}

zombie_melee_notes( state )
{
	self endon( "killanimscript" );
	self endon( "death" );
	state endon( "stop_melee_wait" );
	for ( ;; )
	{
		self waittill( "meleeanim", note );
		if ( !isDefined( note ) )
		{
			note = "undefined";
		}
		if ( note == "end" || note == "finish" || note == "undefined" )
		{
			state.done = true;
			return;
		}
		if ( note == "fire" )
		{
			self zombie_try_hit();
			state.hit_done = true;
			continue;
		}
		self zombie_note_handle( note, "meleeanim" );
	}
}

zombie_melee_timeout( state, maxLen )
{
	self endon( "killanimscript" );
	self endon( "death" );
	state endon( "stop_melee_wait" );
	wait( maxLen );
	state.done = true;
}

zombie_try_hit()
{
	if ( !isDefined( self.enemy ) || !isAlive( self.enemy ) )
	{
		return;
	}
	if ( !isDefined( self.aiweapon ) || self.aiweapon == "" )
	{
		return;
	}
	now = getTime();
	if ( isDefined( self.zm_last_melee_land ) && now - self.zm_last_melee_land < 1000 )
	{
		return;
	}
	reach = 96;
	if ( isDefined( self.meleeattackdist ) )
	{
		reach = self.meleeattackdist + 32;
	}
	if ( distanceSquared( self.origin, self.enemy.origin ) > reach * reach )
	{
		return;
	}
	self.zm_last_melee_land = now;
	self melee();
}
