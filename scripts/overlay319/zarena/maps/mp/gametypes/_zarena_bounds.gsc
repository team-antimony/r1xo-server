// The island addon authors four volume_playspace entities. The fortress one
// is ?135 at (-1192,-776,760), with 21 hulls: stairs, gun decks and the
// arrival path. Use its actual collision, not the much larger region domain.
init()
{
	level.zarena_fortress_playspace = undefined;
	foreach ( volume in getEntArray( "volume_playspace", "targetname" ) )
	{
		codolprintln( "CoDOL zarena bounds: playspace entity=" + volume getEntityNumber() + " origin=" + volume.origin );
		if ( distanceSquared( volume.origin, ( -1192, -776, 760 ) ) < 1 )
			level.zarena_fortress_playspace = volume;
	}
	codolprintln( "CoDOL zarena bounds: fortress playspace=" + isDefined( level.zarena_fortress_playspace ) );
}

eligible( player )
{
	return !level.gameEnded && level.zarena_region == "fortress" &&
	       isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done &&
	       ( !isDefined( level.zarena_transitioning ) || !level.zarena_transitioning ) &&
	       isDefined( level.zarena_fortress_playspace ) &&
	       isDefined( player ) && player.sessionteam == "allies" && player.sessionstate == "playing" &&
	       isAlive( player ) &&
	       ( !isDefined( player.zarena_spawn_in_progress ) || !player.zarena_spawn_in_progress ) &&
	       ( !isDefined( player.zarena_boundary_recovery ) || !player.zarena_boundary_recovery );
}

player_watch()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	outside_at = undefined;
	for ( ;; )
	{
		wait( 0.1 );
		if ( !eligible( self ) || self isTouching( level.zarena_fortress_playspace ) )
		{
			outside_at = undefined;
			continue;
		}
		// A short jump across a seam can leave a hull briefly. A fall onto the
		// lower beach/ingress cannot: the recovery is committed within 0.6 s.
		if ( !isDefined( outside_at ) )
			outside_at = getTime();
		if ( getTime() - outside_at < 500 )
			continue;
		self enforce();
		outside_at = undefined;
	}
}

// Also used by falling/trigger-hurt damage, before laststand or token
// protection can turn a map-exit hit into an ordinary paid death/down.
enforce()
{
	if ( !eligible( self ) || self isTouching( level.zarena_fortress_playspace ) )
		return false;
	self.zarena_boundary_recovery = true;
	codolprintln( "CoDOL zarena bounds: death player=" + self getEntityNumber() + " origin=" + self.origin );
	self suicide();
	return true;
}

recover()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	// Do not ClientSpawn inside player_die's native callback stack.
	wait( 0.1 );
	for ( ;; )
	{
		if ( level.gameEnded || !isDefined( self.zarena_boundary_recovery ) || !self.zarena_boundary_recovery )
			return;
		landing = self maps\mp\gametypes\_zarena::zarena_revive_landing();
		if ( isDefined( landing ) )
		{
			self maps\mp\gametypes\_zarena::zarena_spawn_revived( landing );
			self.zarena_boundary_recovery = undefined;
			return;
		}
		// Occupied or blocked starts and an in-flight region camera are
		// retried. Never invent a beach spawn or spend a revive coin.
		wait( 0.1 );
	}
}
