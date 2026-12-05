// Arena-only presentation and shell state for the island crab model.
#using_animtree( "generic_human" );

/* THE CRAB'S OWN VOICE. The island ships a dedicated crab sound bank
   (zmb_crab_idle / _att / _claw / _dive / _emerge / _exposed_lp / _pain /
   _death), but the crawler clips this script drives are plain zombie prone
   animations, so their embedded sndnt# notetracks play ZOMBIE vocals. Play
   the crab aliases explicitly to override that. Every alias is checked first:
   a zone without the bank must go quiet, never error.
 *
 * _exposed_lp is a LOOPING alias. playSound on it throws ('is a looping
 * alias, use playloopsound instead'), and the throw killed the flip thread
 * mid-animation, so the crab never stood back up. Route the _lp family
 * through playLoopSound. */
crab_sound( alias )
{
	if ( !isDefined( alias ) || alias == "" )
		return;
	if ( !soundExists( alias ) )
		return;
	if ( isSubStr( alias, "_lp" ) )
	{
		self playLoopSound( alias );
		return;
	}
	self playSound( alias );
}

allow_damage( inflictor, attacker, means_of_death )
{
	// The wave's forced retirement must work even when the shell is closed.
	if ( isDefined( self.zarena_crab_cleanup ) && self.zarena_crab_cleanup )
	{
		self.zarena_crab_cleanup = undefined;
		return true;
	}
	if ( isDefined( self.zarena_crab_burrowing ) && self.zarena_crab_burrowing )
		return false;
	if ( isDefined( self.zarena_crab_flip_until ) && getTime() < self.zarena_crab_flip_until )
		return true;
	if ( level.gameEnded || !isDefined( attacker ) ||
	     !isPlayer( attacker ) || !isAlive( attacker ) || attacker.health <= 0 ||
	     attacker.sessionstate != "playing" || ( isDefined( attacker.laststand ) && attacker.laststand ) )
		return false;

	/* THE SHELL. The island's own tip (mp_splashtable row za_crab_hint,
	   "使用近战武器或者爆炸物让螃蟹怪翻身露出弱点") says the shell is flipped
	   by melee OR explosives, and that bullets alone do nothing. The old gate
	   only accepted MOD_MELEE and demanded inflictor == attacker, which both
	   dropped the explosive half and let a plain rifle round through the
	   exposure window as chip damage. */
	if ( ( means_of_death == "MOD_MELEE" && isDefined( inflictor ) && inflictor == attacker ) ||
	     is_explosive( means_of_death ) )
	{
		crab_flip();
		return false;
	}

	/* A shot that cannot open the shell shows the island's own tip. The
	 * exposure window already answered true above, so a flipped crab never
	 * shows this card. event_banner draws for every player, so the cooldown is
	 * level-wide rather than per attacker, and a burst threads nothing. */
	codolprintln( "CoDOL zarena crab hint: shot on ent " + self getEntityNumber() + " mod " + means_of_death +
	              " ready " + level.zarena_present_ready +
	              " cooldown " + ( isDefined( level.zarena_crab_hint_until ) && getTime() < level.zarena_crab_hint_until ) );
	if ( !isDefined( level.zarena_crab_hint_until ) || getTime() >= level.zarena_crab_hint_until )
		crab_hint();
	return false;
}

is_explosive( means_of_death )
{
	return means_of_death == "MOD_GRENADE" || means_of_death == "MOD_GRENADE_SPLASH" ||
	       means_of_death == "MOD_PROJECTILE" || means_of_death == "MOD_PROJECTILE_SPLASH" ||
	       means_of_death == "MOD_EXPLOSIVE";
}

/* Only the follow-up melee executes an exposed enemy. Keep the original
 * damage callback, attacker attribution, death notification and rewards. The
 * opener returned false from allow_damage, so it never reaches this path. */
exposed_melee_damage( inflictor, attacker, damage, means_of_death )
{
	if ( damage <= 0 || means_of_death != "MOD_MELEE" || level.gameEnded ||
	     !isDefined( attacker ) || !isPlayer( attacker ) || !isAlive( attacker ) || attacker.health <= 0 ||
	     !isDefined( inflictor ) || inflictor != attacker ||
	     attacker.sessionteam != "allies" || attacker.sessionstate != "playing" ||
	     ( isDefined( attacker.laststand ) && attacker.laststand ) ||
	     isPlayer( self ) || !isAlive( self ) || self.health <= 0 ||
	     !isDefined( self.is_zombie ) || !self.is_zombie ||
	     !isDefined( self.zarena_is_crab ) || !self.zarena_is_crab ||
	     !isDefined( self.zarena_species ) || self.zarena_species != "crab" ||
	     ( isDefined( self.zarena_crab_burrowing ) && self.zarena_crab_burrowing ) ||
	     !isDefined( self.zarena_crab_flip_until ) || getTime() >= self.zarena_crab_flip_until )
		return damage;
	// max() returns a float in the VM; native finishActorDamage requires int.
	return int( max( damage, self.health ) );
}

/* Publish the deadline now, before this callback returns. No HP is taken
 * by the opener, and follow-up hits cannot restart the exposure timer. */
crab_flip()
{
	self.zarena_crab_flip_until = getTime() + 5000;
	self thread play_flip( self.zarena_crab_flip_until );
}

/* The island tip card, drawn through this mode's own banner path. showHudSplash
 * needs mp/splashTable.csv resident in the server's StringTable pool; the
 * zarena asset category does not mount the MP table, so the lookup returned -1
 * and the card never appeared (no warning either - C1 sends nothing for a
 * missing row). event_banner is the element family this mode already draws
 * every wave/event card with, so it needs no MP table. */
crab_hint()
{
	if ( isDefined( level.zarena_crab_hint_until ) && getTime() < level.zarena_crab_hint_until )
	{
		codolprintln( "CoDOL zarena crab hint: suppressed by cooldown" );
		return;
	}
	level.zarena_crab_hint_until = getTime() + 6000;
	codolprintln( "CoDOL zarena crab hint: drawing banner" );
	maps\mp\gametypes\_zarena_present::event_banner( &"ZARENA_CRAB_HINT", &"ZARENA_CRAB_HINT_DESC", "splash_crab_hint" );
}

play_flip( until )
{
	self endon( "death" );
	level endon( "zarena_end_game" );

	// Melee callbacks can run after this frame's snapshot cut. Publish on the
	// next simulation frame rather than losing the opener to a sealed journal.
	wait( 0.05 );
	if ( !flip_is_current( until ) )
		return;
	fall = %ai_zombie_quad_exposed_in;
	exposed = %ai_zombie_quad_exposed_loop;
	rise = %ai_zombie_quad_exposed_out;
	fall_rate = 2.3;
	fall_length = max( 0.05, getAnimLength( fall ) / fall_rate );
	rise_length = max( 0.05, getAnimLength( rise ) );
	self crab_sound( "zmb_crab_claw" );
	// Native ownership spans every phase; the opener reacts within one frame.
	self animscripted( "zarena_crab_flip", self.origin, self.angles, fall, "zonly_physics", %body, fall_rate, 0.05 );
	codolprintln( "CoDOL zarena crab: flip entity " + self getEntityNumber() );
	wait( fall_length );
	if ( !flip_is_current( until ) )
		return;
	exposed_until = until - rise_length * 1000;
	if ( getTime() < exposed_until )
	{
		self crab_sound( "zmb_crab_exposed_lp" );
		// animscripted accepts at most eight parameters; its ownership expires
		// after the clip, blend and native grace period. Renew once per loop,
		// before that expiry, while the original five-second deadline stays fixed.
		exposed_length = max( 0.05, getAnimLength( exposed ) );
		while ( flip_is_current( until ) && getTime() < exposed_until )
		{
			self animscripted( "zarena_crab_exposed", self.origin, self.angles, exposed, "zonly_physics", %body, 1, 0.12 );
			remaining = ( exposed_until - getTime() ) / 1000.0;
			wait( min( exposed_length, remaining ) );
		}
	}
	if ( !flip_is_current( until ) )
		return;
	self stopLoopSound();
	if ( getTime() < until )
	{
		self animscripted( "zarena_crab_recover", self.origin, self.angles, rise, "zonly_physics", %body, 1, 0.12 );
		wait( rise_length );
	}
	// No notetrack dependency. The deadline also closes the damage/bite gate
	// if animation is interrupted; native scripted state has its own timeout.
	if ( flip_is_current( until ) )
		self stopanimscripted();
}

flip_is_current( until )
{
	return !level.gameEnded && self.health > 0 &&
	       isDefined( self.zarena_crab_flip_until ) && self.zarena_crab_flip_until == until;
}

try_burrow( player )
{
	if ( getTime() < self.zarena_crab_next_burrow ||
	     ( isDefined( self.zarena_crab_flip_until ) && getTime() < self.zarena_crab_flip_until ) ||
	     player.laststand || distanceSquared( self.origin, player.origin ) < 256 * 256 )
		return;

	if ( !isDefined( emergence_point( player ) ) )
	{
		self.zarena_crab_next_burrow = getTime() + 1000;
		return;
	}

	self.zarena_crab_next_burrow = getTime() + 14000;
	self.zarena_crab_burrowing = true;
	self crab_sound( "zmb_crab_dive" );
	self animscripted( "zarena_crab_dig_in", self.origin, self.angles, %ai_zombie_quad_dig_in, "zonly_physics", %body, 1, 0.05 );
	if ( level.zarena_crab_dust_in > 0 )
		playFX( level.zarena_crab_dust_in, self.origin );
	wait( getAnimLength( %ai_zombie_quad_dig_in ) );
	// The target may have moved or gone down during the dive.
	if ( isDefined( player ) && isAlive( player ) && !player.laststand )
	{
		point = emergence_point( player );
		if ( isDefined( point ) )
			self forceTeleport( point, vectorToAngles( player.origin - point ) );
	}
	self crab_sound( "zmb_crab_emerge" );
	self animscripted( "zarena_crab_dig_out", self.origin, self.angles, %ai_zombie_quad_dig_out, "zonly_physics", %body, 1, 0.05 );
	if ( level.zarena_crab_dust_out > 0 )
		playFX( level.zarena_crab_dust_out, self.origin );
	wait( getAnimLength( %ai_zombie_quad_dig_out ) );
	self.zarena_crab_burrowing = false;
	self stopanimscripted();
}

emergence_point( player )
{
	angles = player getPlayerAngles();
	back = anglesToForward( ( 0, angles[ 1 ], 0 ) );
	point = player.origin - back * 144;
	trace = bulletTrace( point + ( 0, 0, 48 ), point - ( 0, 0, 96 ), false, player );
	if ( !isDefined( trace ) || trace[ "fraction" ] >= 1 || trace[ "normal" ][ 2 ] < 0.5 )
		return undefined;
	point = trace[ "position" ] + ( 0, 0, 8 );
	component = codol_navcomponent( point );
	if ( !canSpawn( point ) || component < 0 || component != codol_navcomponent( player.origin ) )
		return undefined;
	return point;
}

move()
{
	self orientmode( "face motion" );
	self animmode( "normal" );
	self.safeToChangeScript = true;
	for ( ;; )
	{
		rate = self maps\mp\gametypes\_zombiemode_locomotion::playback_rate();
		/* THE QUAD CRAWL, NOT THE HUMANOID ONE. ai_zombie_crawl is the humanoid
		 * hands-and-knees loop: it only drives the two arms and the two legs of
		 * that rig, so on the crab model the front claws moved and every rear leg
		 * hung limp ("螃蟹后腿是拖着了 前腿爬"). The island zone ships the whole
		 * quad family (ai_zombie_quad_crawl / _run / _sprint / _idle), authored
		 * for the four-legged crawler zombie, and the crab already used the quad
		 * clips for its shell flip, burrow and death. */
		self setAnimKnobAll( %ai_zombie_quad_crawl, %body, 1, 0.15, rate );
		wait 0.1;
	}
}

idle()
{
	self animmode( "normal" );
	self.safeToChangeScript = true;
	self setAnimKnobAll( %ai_zombie_quad_idle, %body, 1, 0.15, 1 );
	for ( ;; )
		wait 0.1;
}

death()
{
	// The exposed shell stays down on death; do not stand it up to fall again.
	clip = %ai_zombie_crawl_death_v1;
	if ( isDefined( self.zarena_crab_flip_until ) && getTime() < self.zarena_crab_flip_until )
		clip = %ai_zombie_quad_exposed_death;
	/* THE CORPSE WAS STILL TALKING. The crawl clips carry looping sndnt vocals
	 * and the knob swap alone does not stop them on this engine, so a dead crab
	 * kept its loop until the body was retired ("螃蟹死了还一直有音效"). Kill the
	 * loop twice: once before the death vocal, once a moment after the clip swap
	 * (the swap re-arms the clip's notetrack). */
	self stopLoopSound();
	self stopsounds();
	self crab_sound( "zmb_crab_death" );
	self setFlaggedAnimKnobAllRestart( "zarena_crab_death", clip, %body, 1, 0.05, 1 );
	wait 0.25;
	self stopLoopSound();
	wait( max( 0.05, getAnimLength( clip ) - 0.25 ) );
}
