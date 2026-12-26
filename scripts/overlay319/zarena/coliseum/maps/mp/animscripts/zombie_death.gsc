// za_coliseum zombie_death animscript (island bugger/crab hooks omitted).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zombiemode_utility;
#include maps\mp\animscripts\zombie_shared;

#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	self stopsounds();

	// Two-entity aerial creatures (Chomper Flier & EXO Rocket Boss) keep their
	// hidden humanoid actor invisible on death so no standing airborne corpse
	// ever renders while the visible script_model prop explodes cleanly.
	if ( is_true( self.col_is_aerial ) )
	{
		self hide();
		wait( 0.1 );
		return;
	}

	if ( isDefined( self.deathFunction ) )
	{
		successful_death = self [[ self.deathFunction ]]();

		if ( !isDefined( successful_death ) || successful_death )
			return;
	}

	if ( is_true( self.a.nodeath ) )
	{
		wait( 0.1 );
		return;
	}

	beheaded = isDefined( self.zm_severed ) && is_true( self.zm_severed[ "head" ] );
	if ( beheaded && is_true( self.has_legs ) )
	{
		deaths = headshot_deaths();
		self.deathanim = deaths[ randomInt( deaths.size ) ];
	}
	else if ( is_true( self.zm_shotgun_death ) && is_true( self.has_legs ) )
		self.deathanim = %ai_zombie_thundergun_hit_flatonback;

	if ( !isDefined( self.deathanim ) )
	{
		if ( is_true( self.has_legs ) )
			self.deathanim = %ai_zombie_death_v1;
		else
			self.deathanim = %ai_zombie_crawl_death_v1;
	}

	if ( isDefined( self.gib_func ) )
		self thread [[ self.gib_func ]]();

	if ( beheaded )
	{
		level thread neck_spray( self );
		if ( is_true( self.has_legs ) )
			self headshot_reaction();
	}

	self setFlaggedAnimKnobAll( "deathanim", self.deathanim, %body, 1, 0.05, 1 );

	if ( !animHasNotetrack( self.deathanim, "start_ragdoll" ) )
		self thread waitForRagdoll( getAnimLength( self.deathanim ) * 0.35 );

	self DoNoteTracks( "deathanim", self.handle_death_notetracks );

	if ( isDefined( self.deathanimscript ) )
		self [[ self.deathanimscript ]]();
}

headshot_deaths()
{
	deaths = [];
	deaths[ 0 ] = %ai_zombie_death_v1;
	deaths[ 1 ] = %ai_zombie_death_v2;
	deaths[ 2 ] = %ch_dazed_a_death;
	deaths[ 3 ] = %ch_dazed_b_death;
	deaths[ 4 ] = %ch_dazed_c_death;
	deaths[ 5 ] = %ch_dazed_d_death;
	return deaths;
}

headshot_reaction()
{
	reactions = [];
	reactions[ 0 ] = %ai_zombie_shot_arm_left;
	reactions[ 1 ] = %ai_zombie_shot_arm_right;
	reaction = reactions[ randomInt( reactions.size ) ];
	self setFlaggedAnimKnobAll( "headshot_reaction", reaction, %body, 1, 0.05, 1 );
	self DoNoteTracksForTime( 1.0, "headshot_reaction" );
}

neck_spray( corpse )
{
	wait 0.05;
	if ( !isDefined( corpse ) || !isDefined( level.zm_sever_fx ) )
		return;
	carrier = spawn( "script_model", corpse getTagOrigin( "j_head" ) );
	carrier setModel( "tag_origin" );
	carrier.angles = vectorToAngles( ( 0, 0, 1 ) );
	wait 0.05;
	playFxOnTag( level.zm_sever_fx, carrier, "tag_origin" );
	end_time = getTime() + 3000;
	while ( isDefined( corpse ) && getTime() < end_time )
	{
		carrier.origin = corpse getTagOrigin( "j_head" );
		wait 0.05;
	}
	stopFxOnTag( level.zm_sever_fx, carrier, "tag_origin" );
	carrier delete();
}

waitForRagdoll( delay )
{
	self endon( "killanimscript" );

	wait( delay );

	if ( is_true( self.allow_ragdoll ) )
		self startRagdoll();
}
