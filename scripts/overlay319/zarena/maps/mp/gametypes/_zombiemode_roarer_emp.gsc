// Build164 ships juggernaut_scream, zmb_juggernaut_taunt and the sonic attack FX.
// The original server script/constants are absent. These bounded gameplay
// values are authored tuning, not recovered original radius/timing/damage.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	level.zm_roarer_emp_radius = 400;
	level.zm_roarer_emp_duration = 5;
	level.zm_roarer_emp_cooldown = 10;
	level._effect[ "zm_roarer_emp" ] = loadfx( "maps/zombie_temple/fx_ztem_sonic_zombie_attack" );
	start_player_effects( "end_game" );
}

start_player_effects( end_event )
{
	level thread player_effects( end_event );
	level thread end_cleanup( end_event );
}

// Emit half a second into the combat roar, independently of EMP release.
// j_head_end is present on both heavy models; the small forward offset places
// the finite sonic effect just in front of the head, along the actor's +X.
attack_fx()
{
	self endon( "death" );
	self endon( "killanimscript" );
	level endon( "end_game" );
	wait 0.5;
	if ( !self maps\mp\animscripts\zm_juggernaut::can_attack() ||
		self.zm_roarer_emp_state != "windup" )
		return;
	/* The zm_temple sonic FX ships in the zm zones, which a zarena match does
	 * not mount: loadfx left this slot undefined and every roar spammed
	 * "undefined is not an array" script errors (the "第三波的FX" report).
	 * Skip the visual cleanly until an arena-mounted substitute is chosen. */
	if ( !isDefined( level._effect ) || !isDefined( level._effect[ "zm_roarer_emp" ] ) )
		return;
	forward = anglesToForward( self.angles );
	origin = self getTagOrigin( "j_head_end" );
	playFx( level._effect[ "zm_roarer_emp" ], origin + forward * 12,
		forward, anglesToUp( self.angles ) );
}

// Called only after the combat roar finishes. The spawn roar never calls us.
// EMP affects electronics through the real C1 player-state bit; it is not an
// invisible ordinary-zombie melee hit or an invented radial health attack.
release()
{
	if ( !isAlive( self ) || is_true( self.trap_frozen ) ||
		is_true( self.zm_smoke_suppressed ) || is_true( self.zm_special_spawning ) ||
		is_true( self.zm_bookkeeping_death ) || level.gameEnded )
		return;
		/* ClientSpawn leaves this counter undefined on this island build; the
		 * first release++ threw "applied to undefined" (11-22 log). */
		if ( !isDefined( self.zm_special_attacks ) )
			self.zm_special_attacks = 0;
		self.zm_special_attacks++;
	self.zm_special_last_attack = getTime();
	self.zm_roarer_emp_state = "release";
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		/* A leaving player can still be listed with an undefined origin;
		 * distanceSquared on it threw and killed the whole release loop
		 * (11-22 log, line 63). */
		if ( !isDefined( player ) || !isDefined( player.origin ) ||
			!isAlive( player ) || is_true( player.laststand ) ||
			is_true( player.zm_escaped ) || player.sessionstate != "playing" )
			continue;
		if ( distanceSquared( self.origin, player.origin ) > level.zm_roarer_emp_radius * level.zm_roarer_emp_radius )
			continue;
		player apply();
	}
}

// A refresh extends the deadline. It never starts a second timer that could
// clear a newer pulse early, and the victim's effect outlives its attacker.
apply()
{
	until = getTime() + int( level.zm_roarer_emp_duration * 1000 );
	if ( !isDefined( self.zm_roarer_emp_until ) || self.zm_roarer_emp_until < until )
		self.zm_roarer_emp_until = until;
	self.zm_roarer_emp_active = true;
	self setEMPJammed( true );
}

clear()
{
	self.zm_roarer_emp_active = false;
	self.zm_roarer_emp_until = 0;
	// Preserve a separately owned personal EMP if one is present.
	self setEMPJammed( is_true( self.empGrenaded ) );
}

// Match the existing MP personal-EMP duration without loading its gametype
// dependencies. Native splash selection owns grenade range and occlusion.
apply_grenade()
{
	if ( !isAlive( self ) || is_true( self.laststand ) ||
		is_true( self.zm_escaped ) || self.sessionstate != "playing" )
		return;
	self.empGrenaded = true;
	self.empEndTime = getTime() + 10000;
	self setEMPJammed( true );
}

clear_grenade()
{
	self.empGrenaded = false;
	self.empEndTime = 0;
	self setEMPJammed( is_true( self.zm_roarer_emp_active ) );
}

player_effects( end_event )
{
	level endon( end_event );
	for ( ;; )
	{
		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
		{
			player = players[ i ];
			inactive = level.gameEnded || !isAlive( player ) || is_true( player.laststand ) ||
				is_true( player.zm_escaped ) || player.sessionstate != "playing";
			if ( is_true( player.zm_roarer_emp_active ) &&
				( inactive || getTime() >= player.zm_roarer_emp_until ) )
				player clear();
			if ( is_true( player.empGrenaded ) &&
				( inactive || getTime() >= player.empEndTime ) )
				player clear_grenade();
		}
		wait 0.05;
	}
}

end_cleanup( end_event )
{
	level waittill( end_event );
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		if ( is_true( players[ i ].zm_roarer_emp_active ) )
			players[ i ] clear();
		if ( is_true( players[ i ].empGrenaded ) )
			players[ i ] clear_grenade();
	}
}
