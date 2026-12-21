// Clean-room zombie dog animation script for the 3.19 zombie_dog tree.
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
	self.safetochangescript = true;
	self setAnimKnob( %zombie_dog_idle, 1, 0.15, 1 );
	for ( ;; )
	{
		wait( 0.1 );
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
		rate = 1;
		if ( isDefined( self.moveplaybackrate ) )
		{
			rate = self.moveplaybackrate;
		}
		self setAnimKnob( %zombie_dog_run, 1, 0.15, rate );
		wait( 0.2 );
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
		self setAnimKnob( %zombie_dog_run_attack, 1, 0.1, 1 );
		wait( 0.35 );
		if ( isAlive( self.enemy ) && isDefined( self.aiweapon ) && self.aiweapon != "" )
		{
			self dog_check_bite_hit( self.enemy );
		}
		wait( 0.65 );
		self.safetochangescript = true;
		self animmode( "normal" );
	}
}

dog_check_bite_hit( enemy )
{
	dx = enemy.origin[ 0 ] - self.origin[ 0 ];
	dy = enemy.origin[ 1 ] - self.origin[ 1 ];
	dz = abs( enemy.origin[ 2 ] - self.origin[ 2 ] );
	distSq = dx * dx + dy * dy;
	if ( distSq > 3844 || dz > 60 )
	{
		return;
	}
	if ( distSq > 1 )
	{
		dir = vectorNormalize( ( dx, dy, 0 ) );
		fwd = anglesToForward( ( 0, self.angles[ 1 ], 0 ) );
		if ( vectorDot( fwd, dir ) < 0.35 )
		{
			return;
		}
	}
	hit = self melee();
	if ( !isDefined( hit ) && isPlayer( enemy ) && sightTracePassed( self.origin + ( 0, 0, 24 ), enemy getEye(), false, self ) )
	{
		enemy doDamage( 25, self.origin, self, self, 0, "MOD_MELEE" );
	}
}

death()
{
	self endon( "killanimscript" );
	self stopsounds();
	self animmode( "gravity" );
	self setAnimKnob( %zombie_dog_death_front, 1, 0.1, 1 );
	len = getAnimLength( %zombie_dog_death_front );
	if ( len > 0 )
	{
		wait( len );
	}
}

pain()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self setAnimKnob( %zombie_dog_pain_hit_front, 1, 0.1, 1 );
	len = getAnimLength( %zombie_dog_pain_hit_front );
	if ( len > 0 )
	{
		wait( len );
	}
	self.safetochangescript = true;
}
