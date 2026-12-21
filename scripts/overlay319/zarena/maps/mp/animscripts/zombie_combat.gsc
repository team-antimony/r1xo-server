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
			self zombie_melee_wait();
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

zombie_melee_wait()
{
	for ( ;; )
	{
		self waittill( "meleeanim", note );
		if ( !isDefined( note ) )
		{
			note = "undefined";
		}
		if ( note == "end" || note == "finish" || note == "undefined" )
		{
			return;
		}
		if ( note == "fire" )
		{
			self zombie_try_hit();
			continue;
		}
		self zombie_note_handle( note, "meleeanim" );
	}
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
	hit = self melee();
	if ( isDefined( hit ) || !isPlayer( self.enemy ) )
	{
		return;
	}
	dx = self.enemy.origin[ 0 ] - self.origin[ 0 ];
	dy = self.enemy.origin[ 1 ] - self.origin[ 1 ];
	dz = abs( self.enemy.origin[ 2 ] - self.origin[ 2 ] );
	if ( dx * dx + dy * dy <= 6084 && dz <= 72 && sightTracePassed( self.origin + ( 0, 0, 48 ), self.enemy getEye(), false, self ) )
	{
		self.enemy doDamage( 25, self.origin, self, self, 0, "MOD_MELEE" );
	}
}
