/*
	scripts/codol/maps/mp/animscripts/dog_move.gsc

	Adapted from the shipped Black Ops (T5) script source:
		D:\CoD\COD-GSC-Source\T5-STEAM-GSC\maps\mp\animscripts\dog_move.gsc

	Changed for CoDOL:
	  - #include maps\mp\animscripts\utility + ...\shared and every namespaced
	    maps\mp\animscripts\shared::... call now point at the dog-local
	    maps\mp\animscripts\dog_shared module.
	  - setup_sound_variables(): T5's "aml_dog_bark_close" / "aml_dog_bark"
	    are not MP aliases in C1 (the aml_* dog sounds ship only in
	    common_gametype_zm); C1's MP bark is "anml_dog_bark"
	    (common_gametype_mp), so both sets name it.  As in T5 this table is
	    not read by any MP script.
	  - playMovementSounds(): T5 barks while a dog moves from its client
	    script (clientscripts\mp\_dogs.csc playMovementSounds).  C1 runs no
	    client script and its dog notetracks (mp/constconfigstrings_mp.csv
	    6134-6149) only carry footsteps, run start, pain, death and attack
	    sounds, so the running dog was silent.  The CSC state machine is
	    ported to the server here; see the function for the adaptation.
*/

#include maps\mp\animscripts\dog_shared;

//#using_animtree ("dog");

setup_sound_variables()
{
	// these should be ordered by distance far to close
	level.dog_sounds["far"] = spawnstruct();
	level.dog_sounds["close"] = spawnstruct();

	level.dog_sounds["close"].minRange = 0;
	level.dog_sounds["close"].maxRange = 500;
	level.dog_sounds["close"].sound = "anml_dog_bark";
	level.dog_sounds["close"].soundLengthPlaceholder = 0.2;
	level.dog_sounds["close"].afterSoundWaitMin = 0.1;
	level.dog_sounds["close"].afterSoundWaitMax = 0.3;
	level.dog_sounds["close"].minRangeSqr = level.dog_sounds["close"].minRange * level.dog_sounds["close"].minRange;
	level.dog_sounds["close"].maxRangeSqr = level.dog_sounds["close"].maxRange * level.dog_sounds["close"].maxRange;

	level.dog_sounds["far"].minRange = 500;
	level.dog_sounds["far"].maxRange = 0;   // zero meaning infinity
	level.dog_sounds["far"].sound = "anml_dog_bark";
	level.dog_sounds["far"].soundLengthPlaceholder = 0.2;
	level.dog_sounds["far"].afterSoundWaitMin = 0.1;
	level.dog_sounds["far"].afterSoundWaitMax = 0.3;
	level.dog_sounds["far"].minRangeSqr = level.dog_sounds["far"].minRange * level.dog_sounds["far"].minRange;
	level.dog_sounds["far"].maxRangeSqr = level.dog_sounds["far"].maxRange * level.dog_sounds["far"].maxRange;

	setup_movement_sound_variables();
}

// T5 clientscripts\mp\_dogs.csc init(): the movement bark states.  T5's
// aliases are aml_dog_bark (normal), aml_dog_bark_mid (both attack_mid
// states) and aml_dog_bark_close; C1 MP ships one bark, anml_dog_bark, so
// every state names it.  soundLength stands in for the CSC's soundplaying()
// wait and keeps T5's cadence: it is the length of the T5 alias the state
// played, as C1's own sound/soundlength.csv lists it (aml_dog_bark 170 ms,
// aml_dog_bark_mid 170 ms, aml_dog_bark_close 640 ms).
setup_movement_sound_variables()
{
	level.movementStateSound = [];

	level.maxStateSoundDistance = 99999999;

	level.movementStateSound["normal"] = spawnStruct();
	level.movementStateSound["normal"].sound = "anml_dog_bark";
	level.movementStateSound["normal"].waitMax = 4;
	level.movementStateSound["normal"].waitMin = 1;
	level.movementStateSound["normal"].enemyrange = level.maxStateSoundDistance;  // this has no range
	level.movementStateSound["normal"].soundLength = 0.170;
	level.movementStateSound["normal"].localenemyonly = false;

	// this is for everyone other then the enemy
	level.movementStateSound["attack_mid_everyone"] = spawnStruct();
	level.movementStateSound["attack_mid_everyone"].sound = "anml_dog_bark";
	level.movementStateSound["attack_mid_everyone"].waitMax = 2;
	level.movementStateSound["attack_mid_everyone"].waitMin = 0.5;
	level.movementStateSound["attack_mid_everyone"].enemyrange = 1500;
	level.movementStateSound["attack_mid_everyone"].soundLength = 0.170;
	level.movementStateSound["attack_mid_everyone"].localenemyonly = false;

	// this is only for the enemy to hear
	level.movementStateSound["attack_mid_enemy"] = spawnStruct();
	level.movementStateSound["attack_mid_enemy"].sound = "anml_dog_bark";
	level.movementStateSound["attack_mid_enemy"].waitMax = 0.5;
	level.movementStateSound["attack_mid_enemy"].waitMin = 0.01;
	level.movementStateSound["attack_mid_enemy"].enemyrange = 1500;
	level.movementStateSound["attack_mid_enemy"].soundLength = 0.170;
	level.movementStateSound["attack_mid_enemy"].localenemyonly = true;

	// this is only for the enemy to hear
	level.movementStateSound["attack_close_enemy"] = spawnStruct();
	level.movementStateSound["attack_close_enemy"].sound = "anml_dog_bark";
	level.movementStateSound["attack_close_enemy"].waitMax = 0.1;
	level.movementStateSound["attack_close_enemy"].waitMin = 0.01;
	level.movementStateSound["attack_close_enemy"].enemyrange = 1000;
	level.movementStateSound["attack_close_enemy"].soundLength = 0.640;
	level.movementStateSound["attack_close_enemy"].localenemyonly = true;
}

// T5 clientscripts\mp\_dogs.csc playMovementSounds / getMovementSoundState,
// run on the server.  In T5 every client runs this loop for each dog while
// the dog's anim category is "move" and picks the closest state it qualifies
// for: the player the dog is hunting gets the *_enemy states (rapid barks
// within 1500/1000 units), everyone else the everyone states.  The server
// keeps one loop per listener class: the hunted player is sent his stream
// with playSoundToPlayer, every other player the everyone stream.  The loop
// lives as long as dog_move (killanimscript), as the CSC loop lives as long
// as the "move" category.
playMovementSounds()
{
	self endon( "killanimscript" );
	self endon( "death" );

	everyone = spawnStruct();
	everyone.state = "normal";
	everyone.next = 0;
	everyone.wait_time = 0;

	hunted = spawnStruct();
	hunted.state = "normal";
	hunted.next = 0;
	hunted.wait_time = 0;
	hunted.player = undefined;

	while ( 1 )
	{
		enemy = undefined;
		if ( isDefined( self.enemy ) && isPlayer( self.enemy ) )
			enemy = self.enemy;

		// a new quarry starts its own stream, as its client's loop would
		if ( !isDefined( enemy ) || !isDefined( hunted.player ) || hunted.player != enemy )
		{
			hunted.player = enemy;
			hunted.state = "normal";
			hunted.next = 0;
			hunted.wait_time = 0;
		}

		self movementSoundStream( everyone, getMovementSoundState( false ), enemy, false );

		if ( isDefined( enemy ) )
			self movementSoundStream( hunted, getMovementSoundState( true ), enemy, true );

		wait( 0.05 );
	}
}

movementSoundStream( stream, state, enemy, toEnemy )
{
	now = getTime();
	next_sound = false;

	// "New State forcing next sound".  T5 compares waitMax (seconds) with
	// wait_time (milliseconds), so in practice any state change barks at once;
	// kept as shipped.
	if ( state != stream.state && level.movementStateSound[state].waitMax < stream.wait_time )
		next_sound = true;

	if ( !next_sound && now < stream.next )
		return;

	sound = level.movementStateSound[state].sound;
	if ( toEnemy )
	{
		if ( isDefined( enemy ) && !enemy isBot() )
			self playSoundToPlayer( sound, enemy );
	}
	else if ( !isDefined( enemy ) )
	{
		self playSound( sound );
	}
	else
	{
		foreach ( player in level.players )
		{
			if ( !isDefined( player ) || player == enemy || player isBot() )
				continue;
			self playSoundToPlayer( sound, player );
		}
	}

	stream.state = state;
	stream.wait_time = 1000 * randomfloatrange( level.movementStateSound[state].waitMin, level.movementStateSound[state].waitMax );
	stream.next = now + int( level.movementStateSound[state].soundLength * 1000 ) + stream.wait_time;
}

getMovementSoundState( localPlayer )
{
	closest_dist = level.maxStateSoundDistance * level.maxStateSoundDistance;
	closest_key = "normal";

	if ( !isDefined( self.enemy ) )
		return "normal";

	enemy_distance = distancesquared( self.origin, self.enemy.origin );

	stateArray = getArrayKeys( level.movementStateSound );
	for ( i = 0; i < stateArray.size; i++ )
	{
		if ( level.movementStateSound[stateArray[i]].localenemyonly && !localPlayer )
			continue;

		state_dist = level.movementStateSound[stateArray[i]].enemyrange;
		state_dist *= state_dist;

		if ( state_dist < enemy_distance )
			continue;

		if ( state_dist < closest_dist )
		{
			closest_dist = state_dist;
			closest_key = stateArray[i];
		}
	}

	return closest_key;
}

main()
{
	self endon("killanimscript");

	debug_anim_print("dog_move::main()" );
	self SetAimAnimWeights( 0, 0 );

	do_movement = true;

	/#
		if( !debug_allow_movement() )
		{
			do_movement = false;
		}
	#/

	if ( isDefined( level.hostMigrationTimer ) )
	{
		do_movement = false;
	}

	if ( !isdefined( self.traverseComplete ) && !isdefined( self.skipStartMove ) && self.a.movement == "run" && do_movement )
	{
		self startMove();
		blendTime = 0;
	}
	else
	{
		blendTime = 0.2;
	}

	self.traverseComplete = undefined;
	self.skipStartMove = undefined;

	if ( do_movement )
	{
		if ( self.a.movement == "run" )
		{
			debug_anim_print("dog_move::main() - Setting move_run" );
			self setanimstate( "move_run" );
			maps\mp\animscripts\dog_shared::DoNoteTracksForTime(0.1, "done");
			debug_anim_print("dog_move::main() - move_run wait 0.1 done " );
		}
		else
		{
			debug_anim_print("dog_move::main() - Setting move_start ");
			self setanimstate( "move_walk" );
		}
	}

	self thread maps\mp\animscripts\dog_stop::lookAtTarget( "normal" );
	self thread playMovementSounds();

	while ( 1 )
	{
		self moveLoop();

		if ( self.a.movement == "run" )
		{
			if ( self.disableArrivals == false )
			self thread stopMove();

			// if a "run" notify is received while stopping, clear stop anim and go back to moveLoop
			self waittill( "run" );
		}
	}
}

moveLoop()
{
	self endon( "killanimscript" );
	self endon( "stop_soon" );

	while (1)
	{
		do_movement = true;

		/#
			if( !debug_allow_movement() )
			{
				do_movement = false;
			}
		#/

		if ( isDefined( level.hostMigrationTimer ) )
		{
			do_movement = false;
		}

		if( !do_movement )
		{
			self SetAimAnimWeights( 0, 0 );
			self setanimstate( "stop_idle" );
			maps\mp\animscripts\dog_shared::DoNoteTracks( "done" );
			continue;
		}

		if ( self.disableArrivals )
			self.stopAnimDistSq = 0;
		else
			self.stopAnimDistSq = level.dogStoppingDistSq;

		if ( self.a.movement == "run" )
		{
			debug_anim_print("dog_move::moveLoop() - Setting move_run" );
			self setanimstate( "move_run" );
			maps\mp\animscripts\dog_shared::DoNoteTracksForTime(0.2, "done");
			debug_anim_print("dog_move::moveLoop() - move_run wait 0.2 done " );
		}
		else
		{
			assert( self.a.movement == "walk" );

			debug_anim_print("dog_move::moveLoop() - Setting move_walk " );
			self setanimstate( "move_walk" );
			maps\mp\animscripts\dog_shared::DoNoteTracksForTime(0.1, "done");
			debug_anim_print("dog_move::moveLoop() - move_walk wait 0.2 done " );
		}
	}
}

startMoveTrackLookAhead()
{
	self endon("killanimscript");
	for ( i = 0; i < 2; i++ )
	{
		lookaheadAngle = vectortoangles( self.lookaheaddir );
		self set_orient_mode( "face angle", lookaheadAngle );
	}
}

startMove()
{
	debug_anim_print("dog_move::startMove() - Setting move_start " );
	self setanimstate( "move_start" );
	maps\mp\animscripts\dog_shared::DoNoteTracks("done");
	debug_anim_print("dog_move::startMove() - move_start notify done." );

	self animMode( "none" );
	self set_orient_mode( "face motion" );
}


stopMove()
{
	self endon( "killanimscript" );
	self endon( "run" );

	debug_anim_print("dog_move::stopMove() - Setting move_stop" );
	self setanimstate( "move_stop" );
	maps\mp\animscripts\dog_shared::DoNoteTracks("done");
	debug_anim_print("dog_move::stopMove() - move_stop notify done." );
}

getEnemyDistanceSqr()
{
	if ( isdefined(self.enemy) )
	{
		return DistanceSquared( self.origin, self.enemy.origin );
	}

	return (10000 * 10000);
}

getSoundKey( distanceSqr )
{
	keys = getarraykeys(level.dog_sounds);
	for ( i = 0; i < keys.size; i++ )
	{
		sound_set = level.dog_sounds[keys[i]];

		if ( sound_set.minRangeSqr > distanceSqr )
			continue;

		if ( sound_set.maxRangeSqr && sound_set.maxRangeSqr < distanceSqr )
			continue;

		return keys[i];
	}
	return keys[keys.size - 1];
}
