// Clean-room zombie combat/melee animscript: immediate "fire" notetrack, "stop" chaining, no spin-out.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self.allowpain = false;
	self thread restore_pain_on_exit();
	for ( ;; )
	{
		if ( !isDefined( self.enemy ) || !isAlive( self.enemy ) )
		{
			self.safetochangescript = true;
			self animmode( "normal" );
			wait( 0.05 );
			continue;
		}
		if ( !self zombie_enemy_still_close( 5776 ) )
		{
			self.safetochangescript = true;
			self animmode( "normal" );
			wait( 0.05 );
			continue;
		}
		self perform_melee_swing();
		if ( !self zombie_enemy_still_close( 5776 ) )
		{
			self.safetochangescript = true;
			self animmode( "normal" );
			wait( 0.05 );
		}
	}
}

restore_pain_on_exit()
{
	self endon( "death" );
	self waittill( "killanimscript" );
	self.allowpain = true;
}

perform_melee_swing()
{
	self.safetochangescript = false;
	self orientmode( "face enemy" );
	self animmode( "zonly_physics" );
	clip = self zombie_attack_clip();
	if ( !isDefined( clip ) )
	{
		wait( 0.1 );
		return;
	}
	rate = 1.0;
	if ( isDefined( self.animplaybackrate ) )
	{
		rate = self.animplaybackrate;
	}
	if ( soundExists( "melee_swing_large" ) )
	{
		self playSound( "melee_swing_large" );
	}
	self setFlaggedAnimKnobAllRestart( "meleeanim", clip, %body, 1, 0.2, rate );
	self zombie_melee_wait( clip, rate );
}

zombie_enemy_still_close( distSq )
{
	if ( !isDefined( self.enemy ) || !isAlive( self.enemy ) )
	{
		return false;
	}
	if ( abs( self.enemy.origin[ 2 ] - self.origin[ 2 ] ) > 64 )
	{
		return false;
	}
	dx = self.enemy.origin[ 0 ] - self.origin[ 0 ];
	dy = self.enemy.origin[ 1 ] - self.origin[ 1 ];
	return ( dx * dx + dy * dy ) <= distSq;
}

zombie_attack_clip()
{
	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		crawl = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_crawl" );
		if ( isDefined( crawl ) )
		{
			return crawl;
		}
	}
	// Prefer stationary stand swings in close quarters so forward root motion never overshoots the player.
	if ( self zombie_enemy_still_close( 9216 ) )
	{
		stand = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_stand" );
		if ( isDefined( stand ) )
		{
			return stand;
		}
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_walk" );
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
		maxLen = 0.85;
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
		if ( isDefined( self.enemy ) && isAlive( self.enemy ) )
		{
			self orientmode( "face enemy" );
		}
		wait( 0.05 );
	}
	state notify( "stop_melee_wait" );
	if ( !state.hit_done && self zombie_enemy_still_close( 4096 ) )
	{
		self zombie_land_melee_now();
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
		if ( !isDefined( note ) || note == "end" || note == "finish" )
		{
			state.done = true;
			return;
		}
		if ( note == "fire" )
		{
			self zombie_land_melee_now();
			state.hit_done = true;
			continue;
		}
		if ( note == "stop" )
		{
			if ( !self zombie_enemy_still_close( 5184 ) )
			{
				state.done = true;
				return;
			}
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

zombie_land_melee_now()
{
	enemy = self.enemy;
	if ( !isDefined( enemy ) || !isAlive( enemy ) )
	{
		return;
	}
	if ( !isDefined( self.aiweapon ) || self.aiweapon == "" )
	{
		return;
	}
	dx = enemy.origin[ 0 ] - self.origin[ 0 ];
	dy = enemy.origin[ 1 ] - self.origin[ 1 ];
	dz = abs( enemy.origin[ 2 ] - self.origin[ 2 ] );
	distSq = dx * dx + dy * dy;
	if ( distSq > 4624 || dz > 64 )
	{
		return;
	}
	if ( distSq > 1 )
	{
		dir = vectorNormalize( ( dx, dy, 0 ) );
		fwd = anglesToForward( ( 0, self.angles[ 1 ], 0 ) );
		if ( vectorDot( fwd, dir ) < 0.25 )
		{
			return;
		}
	}
	now = getTime();
	if ( isDefined( enemy.zm_melee_slot_until ) && now < enemy.zm_melee_slot_until )
	{
		return;
	}
	enemy.zm_melee_slot_until = now + 480;
	self melee();
}
