// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree( "generic_human" );

// Only the city map links this module. These clips ship in its addon.
register()
{
	level.zhunt_elite_vomit = %evac_vomit_cyborg_attack_1;
	level.zhunt_elite_vomit_death = [];
	level.zhunt_elite_vomit_death[0] = %evac_vomit_cyborg_death_1;
	level.zhunt_elite_vomit_death[1] = %evac_vomit_cyborg_death_2;
	level.zhunt_city_climb = %traverse_cyborg_jump_up_80;
	level.zhunt_street_sighting = ::streetSighting;
	level.zhunt_office_sighting = ::officeSighting;
	level.zhunt_office_breach = ::breachOffice;
	level.zhunt_office_door = getEnt( "office_door", "targetname" );
	if ( isDefined( level.zhunt_office_door ) )
	{
		level.zhunt_office_door.zhunt_clips = level.zhunt_office_door codol_spawnDoorClips();
		level.zhunt_office_splinters = loadFx( "misc/dm_wood_boom_01" );
	}
}

// The driver's "see that thing" line accompanies the figure crossing the far street.
streetSighting()
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level waittill( "zhunt_dialogue_started_5" );
	point = maps\mp\gametypes\_zhunt_flow::entityWithNote( "boss_intro_street" );
	if ( !isDefined( point ) ) return;
	// The street shot shows a rooftop-height silhouette several blocks away.
	titan = sightingTitan( point, 5 );
	if ( !isDefined( titan ) ) return;
	walk = %zombie_finalboss_cutscene_walk;
	titan animScripted( "zhunt_distant_titan", point.origin, point.angles, walk, "noclip" );
	wait( getAnimLength( walk ) );
	if ( isDefined( titan ) ) titan delete();
}

// The waypoint changes from the stair landing to the far side of the office
// just before the major whispers (25:28). The cached touch also covers a
// teammate who reached the landing before the previous objective completed.
officeSighting()
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	while ( !isDefined( level.zhunt_route_seen["_goto_target_3_micro_1_trigger"] ) )
		wait( 0.05 );
	maps\mp\gametypes\_zhunt_story::queue( "13|14|15" );
	point = maps\mp\gametypes\_zhunt_flow::entityWithNote( "boss_intro_office" );
	if ( !isDefined( point ) ) return;
	// The window is 415 units above the street. At the lowest point of the
	// roar the unscaled head is 188 units above the boss's feet.
	titan = sightingTitan( point, 2.8 );
	if ( !isDefined( titan ) ) return;
	clip = %zombie_finalboss_cutscene_roar_teleport;
	seconds = getAnimLength( clip );
	call = seconds * getNotetrackTimes( clip, "sndnt#zh_bigboss_vox_roar" )[0];
	vanish = seconds * getNotetrackTimes( clip, "vfx_finaboss_teleport" )[0];
	titan animScripted( "zhunt_office_titan", point.origin, point.angles, clip, "noclip" );
	titan thread officeStep( clip );
	wait( call );
	// The radio and player movement continue throughout the distortion.
	// The client plays the roar and both footsteps from the clip's sndnt# tracks.
	titan.zhunt_roar_end = getTime() + 5500;
	titan.zhunt_roar_viewers = [];
	foreach ( player in level.players )
		if ( isAlive( player ) && player.sessionstate == "playing" )
		{
			player shellShock( "radiation_high", 5.5 );
			titan.zhunt_roar_viewers[titan.zhunt_roar_viewers.size] = player;
		}
	earthquake( 0.6, 1.5, point.origin, 3500 );
	wait( vanish - call );
	forward = anglesToForward( ( 0, titan.angles[1], 0 ) );
	center = titan maps\mp\animscripts\zhunt_boss_actions::tagPoint( "j_head", (0,0,520) );
	level thread maps\mp\animscripts\zhunt_finalboss::display( level.zhunt_portal_out, center, forward, (0,0,1) );
	wait( seconds - vanish );
	titan delete();
}

sightingTitan( point, scale )
{
	spawner = spawnActorSpawner( "actor_zombie_finalboss", point.origin, point.angles, 1 );
	if ( !isDefined( spawner ) ) return undefined;
	titan = spawner spawnActor();
	spawner delete();
	if ( !isDefined( titan ) ) return undefined;
	titan codol_setZhuntBossRadar( false );
	titan.ignoreall = true;
	titan setCanDamage( false );
	titan.zhunt_model_scale = scale;
	titan setModelScale( scale );
	titan thread removeAtStageEnd();
	// Let the raw actor acquire its animation tree without entering the roster.
	wait( 0.1 );
	titan teleport( point.origin, point.angles );
	return titan;
}

// The office clip poses the feet, but has no root delta. Apply one stride
// of the street clip between the two footsteps in the office clip.
officeStep( clip )
{
	self endon( "death" );
	level endon( "zhunt_stage_finished" );
	feet = getNotetrackTimes( clip, "sndnt#zh_bigboss_fs" );
	walk = %zombie_finalboss_cutscene_walk;
	stride = getNotetrackTimes( walk, "sndnt#zh_bigboss_fs" );
	begin = min( feet[0], feet[1] );
	finish = max( feet[0], feet[1] );
	wait( getAnimLength( clip ) * begin );
	origin = self.origin;
	forward = anglesToForward( (0,self.angles[1],0) );
	seconds = getAnimLength( clip ) * (finish - begin);
	start = getTime();
	while ( getTime() - start < seconds * 1000 )
	{
		phase = (getTime() - start) / (seconds * 1000);
		delta = getMoveDelta( walk, stride[0], stride[0] + (stride[1] - stride[0]) * phase );
		self teleport( origin + forward * delta[0] );
		wait( 0.05 );
	}
	delta = getMoveDelta( walk, stride[0], stride[1] );
	self teleport( origin + forward * delta[0] );
}

removeAtStageEnd()
{
	self endon( "death" );
	level waittill( "zhunt_stage_finished" );
	if ( isDefined( self.zhunt_roar_end ) && getTime() < self.zhunt_roar_end )
		foreach ( player in self.zhunt_roar_viewers )
			if ( isDefined( player ) ) player stopShellShock();
	self delete();
}

// The authored office checkpoint spawns three smokers behind this door. The first
// strikes it from the hall as the squad approaches through the open-plan office.
breachOffice( actor )
{
	impact = maps\mp\gametypes\_zhunt_flow::entityWithNote( "office_door_fx" );
	if ( !isDefined( impact ) ) return;
	wait( 0.1 );
	strike = %ai_zombie_walk_attack_v1;
	if ( isDefined( actor ) && actor.health > 0 )
	{
		from = self.origin - anglesToForward( impact.angles ) * 40;
		actor teleport( from, impact.angles );
		actor animScripted( "zhunt_breach_door", from, impact.angles, strike, "nophysics" );
	}
	contacts = getNotetrackTimes( strike, "fire" );
	phase = 0.5;
	if ( contacts.size ) phase = contacts[0];
	wait( getAnimLength( strike ) * phase );
	playFx( level.zhunt_office_splinters, impact.origin, anglesToForward( impact.angles ) );
	impact playSound( "wood_door_kick" );
	foreach ( clip in self.zhunt_clips )
		if ( isDefined( clip ) ) clip delete();
	self delete();
}
