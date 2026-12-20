// SPDX-License-Identifier: AGPL-3.0-or-later
// Clean-room movement-intent arbitration for Zombies actors.
// Script controllers temporarily own the actor's goal; native pursuit is only
// seeded when no controller is active and the actor has no enemy yet.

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
	if ( owner == "freeze" )
		return 100;
	if ( owner == "smoke" )
		return 80;
	if ( owner == "tear" )
		return 60;
	if ( owner == "entrance" )
		return 50;
	if ( owner == "poi" )
		return 40;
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
	if ( !isDefined( token ) || !is_true( token.active ) )
		return false;
	if ( token.seconds <= 0 )
		return true;
	return token.expires > getTime();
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
	if ( !valid( token ) )
		return false;
	return isDefined( self.zm_move_active ) && self.zm_move_active == token;
}

release( token )
{
	if ( !isDefined( token ) || !is_true( token.active ) )
		return;

	token.active = false;
	self apply();
}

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
	live = [];
	winner = undefined;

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

		live[ live.size ] = token;

		if ( !isDefined( winner ) || token.priority > winner.priority ||
			( token.priority == winner.priority && token.serial > winner.serial ) )
			winner = token;
	}

	self.zm_move_intents = live;
	previous = self.zm_move_active;
	self.zm_move_active = winner;

	if ( isDefined( winner ) )
	{
		self engage( winner, previous );
		return;
	}
	self disengage( previous );
}

engage( winner, previous )
{
	if ( !is_true( self.ignoreall ) )
		self.ignoreall = true;

	if ( self.goalradius != winner.radius )
		self.goalradius = winner.radius;

	if ( isDefined( previous ) && previous == winner && !is_true( winner.retry ) &&
		isDefined( self.zm_move_goal ) && distanceSquared( self.zm_move_goal, winner.goal ) <= 1 )
		return;

	winner.retry = false;
	self.zm_move_goal = winner.goal;
	self setGoalPos( winner.goal );
}

disengage( previous )
{
	if ( is_true( self.ignoreall ) != self.zm_move_base_ignore )
		self.ignoreall = self.zm_move_base_ignore;

	if ( !isDefined( previous ) )
		return;

	if ( isDefined( self.zm_move_base_radius ) )
		self.goalradius = self.zm_move_base_radius;
	self.zm_move_goal = undefined;
	self setGoalPos( self.origin );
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

playback_rate()
{
	rate = 1;
	if ( isDefined( self.moveplaybackrate ) )
		rate = self.moveplaybackrate;

	scale = 1;
	if ( isDefined( self.locomotionrate ) )
		scale = max( 0.15, min( 1, self.locomotionrate ) );
	self.locomotionplaybackscale = scale;
	return rate * scale;
}

at_goal( position, radius )
{
	delta = self.origin - position;
	horizontal = delta[ 0 ] * delta[ 0 ] + delta[ 1 ] * delta[ 1 ];
	return horizontal <= radius * radius && abs( delta[ 2 ] ) <= self.goalheight;
}
