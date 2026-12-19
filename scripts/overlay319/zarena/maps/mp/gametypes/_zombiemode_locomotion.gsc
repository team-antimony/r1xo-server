// Script movement ownership. Native chase owns translation without an intent.
// Entrance/tear end with their synchronous lifecycle; transient controllers
// renew a lease. A token belongs to one acquisition, so a delayed release can
// never clear a replacement, or restore ignoreall over a stronger controller.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	if ( isDefined( self.zm_move_intents ) )
		return;
	self.zm_move_intents = [];
	self.zm_move_serial = 0;
	self.zm_move_base_ignore = is_true( self.ignoreall );
	self.zm_move_base_radius = self.goalradius;
	self thread lease_watch();
}

priority( owner )
{
	switch ( owner )
	{
	case "freeze": return 100;
	case "smoke": return 80;
	case "tear": return 60;
	case "entrance": return 50;
	case "poi": return 40;
	}
	return 0;
}

claim( owner, goal, radius, seconds )
{
	self init();
	if ( !isDefined( self.zm_move_active ) )
		self.zm_move_base_radius = self.goalradius;
	for ( i = 0; i < self.zm_move_intents.size; i++ )
	{
		old = self.zm_move_intents[ i ];
		if ( old.owner == owner )
			old.active = false;
	}
	self.zm_move_serial++;
	token = spawnStruct();
	token.owner = owner;
	token.serial = self.zm_move_serial;
	token.priority = priority( owner );
	token.goal = goal;
	token.radius = max( 4, radius );
	token.seconds = seconds;
	token.active = true;
	self.zm_move_intents[ self.zm_move_intents.size ] = token;
	self renew( token );
	return token;
}

valid( token )
{
	return isDefined( token ) && is_true( token.active ) &&
		( token.seconds <= 0 || token.expires > getTime() );
}

renew( token )
{
	if ( !isDefined( token ) || !is_true( token.active ) )
		return false;
	token.expires = getTime() + int( token.seconds * 1000 );
	self apply();
	return true;
}

goal( token, position, radius, retry )
{
	if ( !valid( token ) )
		return false;
	token.goal = position;
	token.radius = max( 4, radius );
	if ( is_true( retry ) )
		token.retry = true;
	self apply();
	return true;
}

owns( token )
{
	return valid( token ) && isDefined( self.zm_move_active ) && self.zm_move_active == token;
}

release( token )
{
	if ( !isDefined( token ) || !is_true( token.active ) )
		return;
	token.active = false;
	self apply();
}

// Chase never writes through a live script controller. Perception updates an
// acquired enemy every frame; seed only while it has no enemy or script goal.
hunt( player )
{
	self init();
	self apply();
	if ( !isDefined( self.zm_move_active ) && isDefined( player ) && !isDefined( self.enemy ) )
		self setGoalPos( player.origin );
}

enable_hunt()
{
	self init();
	self.zm_move_base_ignore = false;
	self.zm_move_base_radius = self.goalradius;
	self apply();
}

apply()
{
	active = [];
	best = undefined;
	for ( i = 0; i < self.zm_move_intents.size; i++ )
	{
		token = self.zm_move_intents[ i ];
		if ( !valid( token ) )
		{
			if ( is_true( token.active ) && token.owner == "freeze" &&
				isDefined( self.zm_move_active ) && self.zm_move_active == token )
			{
				self.trap_frozen = false;
				self notify( "zm_trap_thaw" );
				self stopanimscripted();
			}
			token.active = false;
			continue;
		}
		active[ active.size ] = token;
		if ( !isDefined( best ) || token.priority > best.priority ||
			( token.priority == best.priority && token.serial > best.serial ) )
			best = token;
	}
	self.zm_move_intents = active;
	previous = self.zm_move_active;
	self.zm_move_active = best;
	if ( isDefined( best ) )
	{
		if ( !is_true( self.ignoreall ) )
			self.ignoreall = true;
		// The native radius setter resets goalNotified. A lease heartbeat must
		// not repeatedly signal arrival or rebuild an unchanged route.
		if ( self.goalradius != best.radius )
			self.goalradius = best.radius;
		// Reissuing an unchanged goal clears the native chase route/radius.
		if ( !isDefined( previous ) || previous != best || is_true( best.retry ) || !isDefined( self.zm_move_goal ) ||
			distanceSquared( self.zm_move_goal, best.goal ) > 1 )
		{
			best.retry = false;
			self.zm_move_goal = best.goal;
			self setGoalPos( best.goal );
		}
		return;
	}
	if ( is_true( self.ignoreall ) != self.zm_move_base_ignore )
		self.ignoreall = self.zm_move_base_ignore;
	if ( isDefined( previous ) )
	{
		if ( isDefined( self.zm_move_base_radius ) )
			self.goalradius = self.zm_move_base_radius;
		self.zm_move_goal = undefined;
		// Do not continue toward an expired POI before perception reacquires.
		self setGoalPos( self.origin );
	}
}

lease_watch()
{
	self endon( "death" );
	self endon( "zombie_delete" );
	for ( ;; )
	{
		wait( 0.1 );
		self apply();
		if ( is_true( self.zm_smoke_suppressed ) && !valid( self.zm_smoke_intent ) )
			self.zm_smoke_suppressed = false;
	}
}

// This factor describes native translation only. Attack, pain, traverse and
// board notetracks continue to use the authored animplaybackrate.
playback_rate()
{
	rate = 1;
	if ( isDefined( self.moveplaybackrate ) )
		rate = self.moveplaybackrate;
	feedback = 1;
	if ( isDefined( self.locomotionrate ) )
		feedback = max( 0.15, min( 1, self.locomotionrate ) );
	self.locomotionplaybackscale = feedback;
	return rate * feedback;
}

// Match the native goal event: horizontal radius plus the actor goalheight.
at_goal( position, radius )
{
	delta = self.origin - position;
	return delta[ 0 ] * delta[ 0 ] + delta[ 1 ] * delta[ 1 ] <= radius * radius &&
		abs( delta[ 2 ] ) <= self.goalheight;
}
