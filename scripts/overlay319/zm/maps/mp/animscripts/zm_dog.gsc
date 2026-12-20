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
		if ( isDefined( self.enemy ) && isAlive( self.enemy ) &&
		     distanceSquared( self.origin, self.enemy.origin ) <= 10000 &&
		     isDefined( self.aiweapon ) && self.aiweapon != "" )
		{
			self melee();
		}
		wait( 0.65 );
		self.safetochangescript = true;
		self animmode( "normal" );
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
