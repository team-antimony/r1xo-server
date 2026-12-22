// Clean-room zombie dog animscript: notetrack combat, bark/growl idle, directional pain/death.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "zombie_dog" );

init()
{
	self.a = spawnStruct();
	self.a.pose = "stand";
	self.a.movement = "run";
	self.animname = "zombie_dog";
	self.has_legs = true;
	self.animplaybackrate = 1;
	self.moveplaybackrate = 1;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 1024;
	self.safetochangescript = true;
	self setTalkToSpecies( "zombie_dog" );
}

stop()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self animmode( "normal" );
	self orientmode( "face enemy or motion" );
	self.safetochangescript = true;
	for ( ;; )
	{
		pick = randomInt( 3 );
		clip = %zombie_dog_attackidle;
		if ( pick == 1 )
		{
			clip = %zombie_dog_attackidle_bark;
		}
		else if ( pick == 2 )
		{
			clip = %zombie_dog_attackidle_growl;
		}
		self setFlaggedAnimKnobRestart( "dogidle", clip, 1, 0.2, 1 );
		len = getAnimLength( clip );
		if ( !isDefined( len ) || len <= 0.2 )
		{
			len = 1.0;
		}
		wait( len );
	}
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
		if ( !isDefined( self.needs_run_update ) || self.needs_run_update || ticks >= 10 )
		{
			rate = 1.0;
			if ( isDefined( self.moveplaybackrate ) )
			{
				rate = self.moveplaybackrate;
			}
			self.needs_run_update = false;
			ticks = 0;
			self setFlaggedAnimKnob( "dogrun", %zombie_dog_run, 1, 0.2, rate );
		}
		ticks = ticks + 1;
		wait( 0.1 );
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
		self dog_bite_swing();
		self.safetochangescript = true;
		self animmode( "normal" );
		wait( 0.05 );
	}
}

dog_bite_swing()
{
	self.safetochangescript = false;
	self orientmode( "face enemy" );
	self animmode( "zonly_physics" );
	clip = %zombie_dog_run_attack;
	if ( randomInt( 2 ) == 1 )
	{
		clip = %zombie_dog_run_attack_low;
	}
	self setFlaggedAnimKnobRestart( "dogattack", clip, 1, 0.15, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.15 )
	{
		len = 0.85;
	}
	state = spawnStruct();
	state.hit_done = false;
	state.done = false;
	self thread dog_attack_notes( state );
	self thread dog_attack_timeout( state, len );
	while ( !state.done )
	{
		if ( isDefined( self.enemy ) && isAlive( self.enemy ) )
		{
			self orientmode( "face enemy" );
		}
		wait( 0.05 );
	}
	state notify( "stop_dog_wait" );
	if ( !state.hit_done )
	{
		self dog_land_bite_now();
	}
}

dog_attack_notes( state )
{
	self endon( "killanimscript" );
	self endon( "death" );
	state endon( "stop_dog_wait" );
	for ( ;; )
	{
		self waittill( "dogattack", note );
		if ( !isDefined( note ) || note == "end" || note == "finish" )
		{
			state.done = true;
			return;
		}
		if ( note == "fire" || note == "dog_bite" )
		{
			self dog_land_bite_now();
			state.hit_done = true;
		}
	}
}

dog_attack_timeout( state, maxLen )
{
	self endon( "killanimscript" );
	self endon( "death" );
	state endon( "stop_dog_wait" );
	wait( maxLen );
	state.done = true;
}

dog_land_bite_now()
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
	if ( distSq > 5184 || dz > 60 )
	{
		return;
	}
	if ( distSq > 1 )
	{
		dir = vectorNormalize( ( dx, dy, 0 ) );
		fwd = anglesToForward( ( 0, self.angles[ 1 ], 0 ) );
		if ( vectorDot( fwd, dir ) < 0.30 )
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

death()
{
	self endon( "killanimscript" );
	self stopsounds();
	self animmode( "gravity" );
	clip = self pick_dog_death();
	self setFlaggedAnimKnobRestart( "dogdeath", clip, 1, 0.08, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 1.0;
	}
	wait( len * 0.65 );
	self startRagdoll();
	wait( len * 0.35 );
}

pick_dog_death()
{
	if ( isDefined( self.zm_death_kind ) && self.zm_death_kind == "tesla" )
	{
		return %zombie_dog_tesla_death_a;
	}
	r = randomInt( 4 );
	if ( r == 1 )
	{
		return %zombie_dog_death_hit_back;
	}
	if ( r == 2 )
	{
		return %zombie_dog_death_hit_left;
	}
	if ( r == 3 )
	{
		return %zombie_dog_death_hit_right;
	}
	return %zombie_dog_death_front;
}

pain()
{
	self endon( "killanimscript" );
	self endon( "death" );
	r = randomInt( 4 );
	clip = %zombie_dog_pain_hit_front;
	if ( r == 1 )
	{
		clip = %zombie_dog_pain_hit_back;
	}
	else if ( r == 2 )
	{
		clip = %zombie_dog_pain_hit_left;
	}
	else if ( r == 3 )
	{
		clip = %zombie_dog_pain_hit_right;
	}
	self setFlaggedAnimKnobRestart( "dogpain", clip, 1, 0.1, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 0.45;
	}
	wait( len );
	self.safetochangescript = true;
}

pick_dog_jump_clip( begin_origin, end_origin, animscript )
{
	if ( isDefined( end_origin ) )
	{
		dz = begin_origin[ 2 ] - end_origin[ 2 ];
		if ( dz >= 160 )
		{
			return %zombie_dog_traverse_down_190;
		}
		if ( dz >= 110 )
		{
			return %zombie_dog_traverse_down_126;
		}
		if ( dz >= 70 )
		{
			return %zombie_dog_traverse_down_96;
		}
		if ( dz >= 30 )
		{
			return %zombie_dog_traverse_down_40;
		}
		if ( dz <= -60 )
		{
			return %zombie_dog_traverse_up_80;
		}
		if ( dz <= -28 )
		{
			return %zombie_dog_traverse_up_40;
		}
	}
	if ( isDefined( animscript ) && isSubStr( animscript, "mantle" ) )
	{
		return %zombie_dog_run_jump_window_40;
	}
	return %zombie_dog_run_jump_40;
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
	clip = pick_dog_jump_clip( begin_origin, end_origin, animscript );
	self animmode( "nogravity" );
	self animmode( "noclip" );
	self setFlaggedAnimKnobRestart( "dogjump", clip, 1, 0.15, 1 );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.1 )
	{
		len = 0.8;
	}
	wait( len );
	self animmode( "gravity" );
	self.allowpain = true;
	self setFlaggedAnimKnob( "dogrun", %zombie_dog_run, 1, 0.2, 1 );
}
