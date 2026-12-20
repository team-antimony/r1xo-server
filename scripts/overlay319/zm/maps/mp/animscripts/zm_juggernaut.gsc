// Clean-room juggernaut animation script for the 3.19 generic_human tree.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree( "generic_human" );

spawn_roar()
{
	self endon( "death" );
	self playSound( "zmb_juggernaut_spawn" );
}

init()
{
	self.a = spawnStruct();
	self.a.pose = "stand";
	self.a.movement = "walk";
	self.animname = "zombie_juggernaut";
	self.has_legs = true;
	self.animplaybackrate = 1;
	self.moveplaybackrate = 1;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 1024;
	self.safetochangescript = true;
	self setTalkToSpecies( "zombie_juggernaut", "zombie_juggernaut_melee" );
}

stop()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self animmode( "normal" );
	self.safetochangescript = true;
	for ( ;; )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_pool_first( "idle_stand" );
		if ( isDefined( clip ) )
		{
			self setFlaggedAnimKnobAll( "idleanim", clip, %body, 1, 0.3, 1 );
			self zombie_note_pump_for_time( 1.0, "idleanim", undefined );
		}
		else
		{
			wait( 0.1 );
		}
	}
}

move()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self animmode( "normal" );
	self orientmode( "face motion" );
	self.safetochangescript = true;
	for ( ;; )
	{
		group = "walk";
		if ( isDefined( self.zombie_move_speed ) )
		{
			if ( self.zombie_move_speed == "run" )
			{
				group = "run";
			}
			else if ( self.zombie_move_speed == "sprint" )
			{
				group = "sprint";
			}
		}
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
		if ( isDefined( clip ) )
		{
			rate = 1;
			if ( isDefined( self.moveplaybackrate ) )
			{
				rate = self.moveplaybackrate;
			}
			self setFlaggedAnimKnobAll( "runanim", clip, %body, 1, 0.2, rate );
			self zombie_note_pump_for_time( 0.4, "runanim", undefined );
		}
		else
		{
			wait( 0.1 );
		}
	}
}

combat()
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
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_stand" );
		if ( isDefined( clip ) )
		{
			rate = 1;
			if ( isDefined( self.animplaybackrate ) )
			{
				rate = self.animplaybackrate;
			}
			self setFlaggedAnimKnobAllRestart( "meleeanim", clip, %body, 1, 0.2, rate );
			wait( 0.5 );
			if ( isDefined( self.enemy ) && isAlive( self.enemy ) &&
			     distanceSquared( self.origin, self.enemy.origin ) <= 14400 &&
			     isDefined( self.aiweapon ) && self.aiweapon != "" )
			{
				self melee();
			}
			wait( 0.5 );
		}
		self.safetochangescript = true;
		self animmode( "normal" );
		wait( 0.05 );
	}
}

death()
{
	self endon( "killanimscript" );
	self stopsounds();
	self animmode( "gravity" );
	clip = undefined;
	if ( isDefined( self.deathanim ) )
	{
		clip = self.deathanim;
	}
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death" );
	}
	if ( !isDefined( clip ) )
	{
		wait( 0.5 );
		return;
	}
	self setFlaggedAnimKnobAllRestart( "deathanim", clip, %body, 1, 0.05, 1 );
	len = getAnimLength( clip );
	if ( len <= 0 )
	{
		len = 1.5;
	}
	self zombie_note_pump_for_time( len + 0.1, "deathanim", undefined );
}

pain()
{
	self endon( "killanimscript" );
	self endon( "death" );
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "pain" );
	if ( !isDefined( clip ) )
	{
		return;
	}
	self animmode( "gravity" );
	self setFlaggedAnimKnobAll( "painanim", clip, %body, 1, 0.1, 1 );
	len = getAnimLength( clip );
	if ( len <= 0 )
	{
		len = 0.6;
	}
	self zombie_note_pump_for_time( len, "painanim", undefined );
	self animmode( "normal" );
}

flashed()
{
	self endon( "killanimscript" );
	self endon( "death" );
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "flash" );
	if ( !isDefined( clip ) )
	{
		return;
	}
	self animmode( "gravity" );
	self setFlaggedAnimKnobAllRestart( "flashanim", clip, %body, 1, 0.2, 1 );
	len = getAnimLength( clip );
	if ( len <= 0 )
	{
		len = 0.8;
	}
	self zombie_note_pump_for_time( len, "flashanim", undefined );
	self animmode( "normal" );
}

turn()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self orientmode( "face motion" );
	for ( ;; )
	{
		wait( 0.05 );
	}
}

jump( begin_origin, begin_angles, end_origin, animscript )
{
	self endon( "killanimscript" );
	self endon( "death" );
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "traverse_walk" );
	if ( !isDefined( clip ) )
	{
		wait( 0.5 );
		return;
	}
	self animmode( "nogravity" );
	self animmode( "noclip" );
	self setFlaggedAnimKnobAllRestart( "traverseanim", clip, %body, 1, 0.2, 1 );
	len = getAnimLength( clip );
	if ( len <= 0 )
	{
		len = 1.0;
	}
	self zombie_note_pump_for_time( len, "traverseanim", undefined );
	self animmode( "gravity" );
}
