// Clean-room zombie animation notetrack helpers.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

zombie_pick_tear_clip()
{
	if ( isDefined( self.has_legs ) && !self.has_legs )
	{
		return maps\mp\gametypes\_zombie_anims::zombie_random_anim( "boardtear_crawl" );
	}
	side = randomInt( 3 );
	group = "boardtear_m";
	if ( side == 1 )
	{
		group = "boardtear_l";
	}
	else if ( side == 2 )
	{
		group = "boardtear_r";
	}
	clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
	if ( !isDefined( clip ) )
	{
		clip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_stand" );
	}
	return clip;
}

zombie_play_tear_anim( barrierOrigin )
{
	if ( !isDefined( self ) || !isAlive( self ) )
	{
		return 0.9;
	}
	if ( isDefined( barrierOrigin ) )
	{
		delta = barrierOrigin - self.origin;
		if ( lengthSquared( ( delta[ 0 ], delta[ 1 ], 0 ) ) > 4 )
		{
			self orientmode( "face angle", vectorToAngles( delta )[ 1 ], 1 );
		}
	}
	clip = self zombie_pick_tear_clip();
	if ( !isDefined( clip ) )
	{
		return 0.9;
	}
	rate = 1.0;
	if ( isDefined( self.animplaybackrate ) )
	{
		rate = self.animplaybackrate;
	}
	self setFlaggedAnimKnobAllRestart( "tearanim", clip, %body, 1, 0.25, rate );
	len = getAnimLength( clip );
	if ( !isDefined( len ) || len <= 0.2 )
	{
		return 1.2;
	}
	if ( len > 2.2 )
	{
		len = 2.2;
	}
	return len;
}

zombie_note_init()
{
	if ( isDefined( level.zombie_note_ready ) )
	{
		return;
	}
	level.zombie_note_ready = true;
	level.zombie_note_handlers = [];
	level.zombie_run_anim_update_time = 0.4;
	level.zombie_pain_interval = 1.5;
}

zombie_note_register( note, handler )
{
	zombie_note_init();
	level.zombie_note_handlers[ note ] = handler;
}

zombie_note_handle( note, flag )
{
	zombie_note_init();
	if ( !isDefined( note ) )
	{
		note = "undefined";
	}
	if ( isDefined( level.zombie_note_handlers[ note ] ) )
	{
		return self [[ level.zombie_note_handlers[ note ] ]]( note, flag );
	}
	if ( isSubStr( note, "sndnt#" ) )
	{
		return undefined;
	}
	switch ( note )
	{
	case "end":
	case "finish":
	case "undefined":
		return note;
	case "stop anim":
		self stopanimscripted();
		return note;
	case "movement_stop":
		self.zombie_movement = "stop";
		break;
	case "movement_walk":
		self.zombie_movement = "walk";
		break;
	case "movement_run":
		self.zombie_movement = "run";
		break;
	case "pose_stand":
		self.zombie_pose = "stand";
		break;
	case "pose_crouch":
		self.zombie_pose = "crouch";
		break;
	case "pose_prone":
		self.zombie_pose = "prone";
		break;
	}
	return undefined;
}

zombie_note_pump_for_time( time, flag, callback )
{
	zombie_note_init();
	holder = spawnStruct();
	self thread zombie_note_pump( flag, callback, holder );
	wait( time * 1.0 );
	if ( isDefined( holder ) )
	{
		holder notify( "stop_notetracks" );
	}
}

zombie_note_pump( flag, callback, holder )
{
	self endon( "killanimscript" );
	self endon( "death" );
	holder endon( "stop_notetracks" );
	for ( ;; )
	{
		self waittill( flag, note );
		if ( !isDefined( note ) )
		{
			note = "undefined";
		}
		val = self zombie_note_handle( note, flag );
		if ( isDefined( callback ) )
		{
			val = self [[ callback ]]( note, flag );
		}
	}
}
