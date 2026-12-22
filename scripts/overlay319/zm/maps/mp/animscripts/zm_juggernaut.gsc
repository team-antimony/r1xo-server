// Clean-room juggernaut animscript using mounted 3.19 Juggernaut_*_zm & heavy_cyborg clips.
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
	self.meleeattackdist = 68;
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
	clip = maps\mp\gametypes\_zombie_anims::zombie_pool_first( "jugg_idle" );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_pool_first( "idle_stand" );
	}
	if ( isDefined( clip ) )
	{
		self setFlaggedAnimKnobAll( "idleanim", clip, %body, 1, 0.3, 1 );
	}
	for ( ;; )
	{
		wait( 0.5 );
	}
}

pick_jugg_move_clip()
{
	speed = "walk";
	if ( isDefined( self.zombie_move_speed ) )
	{
		speed = self.zombie_move_speed;
	}
	if ( !isDefined( self.jugg_cached_clip ) || !isDefined( self.jugg_cached_speed ) || self.jugg_cached_speed != speed )
	{
		group = "jugg_walk";
		if ( speed == "run" )
		{
			group = "jugg_run";
		}
		else if ( speed == "sprint" )
		{
			group = "jugg_sprint";
		}
		self.jugg_cached_clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
		if ( !isDefined( self.jugg_cached_clip ) )
		{
			self.jugg_cached_clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jugg_walk" );
		}
		self.jugg_cached_speed = speed;
	}
	return self.jugg_cached_clip;
}

apply_jugg_move_anim()
{
	clip = self pick_jugg_move_clip();
	if ( !isDefined( clip ) )
	{
		return;
	}
	rate = 1.0;
	if ( isDefined( self.moveplaybackrate ) )
	{
		rate = self.moveplaybackrate;
	}
	self.needs_run_update = false;
	self setFlaggedAnimKnobAll( "runanim", clip, %body, 1, 0.25, rate );
}

move()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self animmode( "normal" );
	self orientmode( "face motion" );
	self.safetochangescript = true;
	self.needs_run_update = true;
	ticks = 0;
	for ( ;; )
	{
		if ( !isDefined( self.needs_run_update ) || self.needs_run_update || ticks >= 8 )
		{
			self apply_jugg_move_anim();
			ticks = 0;
		}
		ticks = ticks + 1;
		wait( 0.15 );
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
			self.safetochangescript = true;
			self animmode( "normal" );
			wait( 0.05 );
			continue;
		}
		self jugg_melee_swing();
		self.safetochangescript = true;
		self animmode( "normal" );
		wait( 0.05 );
	}
}

jugg_melee_swing()
{
	self.safetochangescript = false;
	self orientmode( "face enemy" );
	self animmode( "zonly_physics" );
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jugg_attack" );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_stand" );
	}
	if ( !isDefined( clip ) )
	{
		wait( 0.2 );
		return;
	}
	self setFlaggedAnimKnobAllRestart( "meleeanim", clip, %body, 1, 0.2, 1.0 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.2 )
	{
		len = 1.0;
	}
	wait( len * 0.45 );
	self jugg_try_hit();
	wait( len * 0.45 );
}

jugg_try_hit()
{
	enemy = self.enemy;
	if ( !isDefined( enemy ) || !isAlive( enemy ) || !isDefined( self.aiweapon ) || self.aiweapon == "" )
	{
		return;
	}
	dx = enemy.origin[ 0 ] - self.origin[ 0 ];
	dy = enemy.origin[ 1 ] - self.origin[ 1 ];
	dz = abs( enemy.origin[ 2 ] - self.origin[ 2 ] );
	distSq = dx * dx + dy * dy;
	if ( distSq > 5776 || dz > 72 )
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
	self melee();
}

death()
{
	self endon( "killanimscript" );
	self stopsounds();
	self animmode( "gravity" );
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "death" );
	if ( isDefined( clip ) )
	{
		self setFlaggedAnimKnobAllRestart( "deathanim", clip, %body, 1, 0.05, 1 );
		len = getAnimLength( clip );
		if ( !isDefined( len ) || len <= 0.1 )
		{
			len = 1.5;
		}
		wait( len * 0.65 );
		self startRagdoll();
		wait( len * 0.35 );
		return;
	}
	self startRagdoll();
	wait( 0.5 );
}

pain()
{
	self endon( "killanimscript" );
	self endon( "death" );
	if ( isDefined( self.allowpain ) && !self.allowpain )
	{
		return;
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "pain" );
	if ( !isDefined( clip ) )
	{
		return;
	}
	self animmode( "gravity" );
	self setFlaggedAnimKnobAll( "painanim", clip, %body, 1, 0.1, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 0.5;
	}
	self zombie_note_pump_for_time( len, "painanim", undefined );
	self animmode( "normal" );
}

flashed()
{
	self endon( "killanimscript" );
	self endon( "death" );
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "jugg_flash" );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "flash" );
	}
	if ( !isDefined( clip ) )
	{
		return;
	}
	self animmode( "gravity" );
	self setFlaggedAnimKnobAllRestart( "flashanim", clip, %body, 1, 0.2, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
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
	if ( !isDefined( begin_origin ) )
	{
		return;
	}
	self.allowpain = false;
	if ( isDefined( begin_angles ) )
	{
		self orientmode( "face angle", begin_angles[ 1 ], 1 );
	}
	clip = self maps\mp\animscripts\zombie_jump::pick_traverse_clip( begin_origin, end_origin, animscript );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "traverse_walk" );
	}
	if ( !isDefined( clip ) )
	{
		self.allowpain = true;
		return;
	}
	self animmode( "nogravity" );
	self animmode( "noclip" );
	self setFlaggedAnimKnobAllRestart( "traverseanim", clip, %body, 1, 0.2, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 1.0;
	}
	self zombie_note_pump_for_time( len, "traverseanim", undefined );
	self animmode( "gravity" );
	self.allowpain = true;
	self apply_jugg_move_anim();
}
