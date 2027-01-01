// SPDX-License-Identifier: AGPL-3.0-or-later
// Chapter data comes from the authenticated addon StringTables and MapEnts.
// Shared task, campaign, shop, actor and HUD services have no chapter IDs.
init()
{
	level.zhunt_route_seen = [];
	level.zhunt_route_volumes = [];
	level.zhunt_zone_events = [];
	for ( row = 0; row < 512; row++ )
	{
		if ( tableLookupByRow( level.zhunt_spawn_table, row, 0 ) == "" )
			break;
		event = tableLookupByRow( level.zhunt_spawn_table, row, 5 );
		if ( event != "" )
			level.zhunt_zone_events[event] = true;
	}
	zoneTriggers();
}

run()
{
	level endon( "zhunt_stage_finished" );
	if ( !loadTasks() )
	{
		maps\mp\gametypes\_zhuntmode::finish( false, "missing_mission_data" );
		return;
	}
	maps\mp\gametypes\_zhunt_story::init();
	for ( index = 0; index < level.zhunt_task_order.size; index++ )
	{
		id = level.zhunt_task_order[index];
		task = level.zhunt_tasks[id];
		if ( !maps\mp\gametypes\_zhunt_mission::begin( id ) )
			return;
		maps\mp\gametypes\_zhunt_enemies::missionStarted( int( id ), task.kind );
		maps\mp\gametypes\_zhunt_vehicle::missionStarted( id, task.kind );
		level notify( "zhunt_story_event", task.start_event );
		[[level.zhunt_taskDialogue]]( task, false );
		success = false;
		switch ( task.kind )
		{
		case "goto_target":
			success = reach( task );
			break;
		case "obstacle":
		case "protect":
		case "domination":
			success = defend( task );
			break;
		case "boss":
			success = boss( task );
			break;
		}
		if ( level.gameEnded || level.zhunt_travelling )
			return;
		if ( !success )
		{
			level notify( "zhunt_story_event", task.fail_event );
			maps\mp\gametypes\_zhuntmode::finish( false, "mission_" + id + "_failed" );
			return;
		}
		if ( !maps\mp\gametypes\_zhunt_mission::complete( id ) )
			return;
		maps\mp\gametypes\_zhunt_enemies::checkpointReached();
		maps\mp\gametypes\_zhunt_vehicle::missionCompleted( id, task.kind );
		[[level.zhunt_taskDialogue]]( task, true );
		level notify( "zhunt_story_event", task.complete_event );
		maps\mp\gametypes\_zhuntmode::award( task.reward, "mission_" + id );
		checkpoint( task.origin );
		// A chapter may play a scene and move the checkpoint before the next task.
		[[level.zhunt_openRoute]]( task );
	}
	maps\mp\gametypes\_zhuntmode::stageComplete();
}

loadTasks()
{
	level.zhunt_task_order = [];
	level.zhunt_fallback_route = buildFallbackRoute();
	fallbackIdx = 0;
	for ( row = 0; row < 64; row++ )
	{
		id = tableLookupByRow( level.zhunt_mission_table, row, 0 );
		if ( id == "" )
			break;
		kind = tableLookupByRow( level.zhunt_mission_table, row, 1 );
		name = kind + "_" + id;
		point = entityWithNote( name );
		if ( kind == "boss" )
		{
			points = structs( "boss_spawn_point", "targetname" );
			if ( points.size > 0 )
				point = points[0];
		}
		if ( !isDefined( point ) && level.zhunt_fallback_route.size > 0 )
		{
			if ( kind == "boss" )
				point = level.zhunt_fallback_route[level.zhunt_fallback_route.size - 1];
			else
			{
				idx = fallbackIdx;
				if ( idx >= level.zhunt_fallback_route.size )
					idx = level.zhunt_fallback_route.size - 1;
				point = level.zhunt_fallback_route[idx];
				fallbackIdx++;
			}
		}
		if ( !isDefined( point ) )
		{
			codolPrintLn( "CoDOL zhunt: missing authored mission point " + name );
			return false;
		}
		text = tableLookupByRow( level.zhunt_mission_table, row, 11 );
		task = maps\mp\gametypes\_zhunt_mission::add( id, kind, text, point.origin, "" );
		if ( !isDefined( task ) )
			return false;
		task.point = point;
		task.parameters = strTok( tableLookupByRow( level.zhunt_mission_table, row, 2 ), "|" );
		task.start_event = tableLookupByRow( level.zhunt_mission_table, row, 4 );
		task.complete_event = tableLookupByRow( level.zhunt_mission_table, row, 5 );
		task.fail_event = tableLookupByRow( level.zhunt_mission_table, row, 6 );
		task.reward = int( tableLookupByRow( level.zhunt_mission_table, row, 7 ) );
		task.time_limit = int( tableLookupByRow( level.zhunt_mission_table, row, 9 ) );
		task.preparation = int( tableLookupByRow( level.zhunt_mission_table, row, 13 ) );
		level.zhunt_task_order[level.zhunt_task_order.size] = id;
	}
	return level.zhunt_task_order.size > 0;
}

buildFallbackRoute()
{
	route = [];
	// Retail 3.19 zhunt_addon_* client zones carry numEntityChars=0; fall back
	// to real authored base-map checkpoint/landmark/spawn entities when absent.
	preferred = strTok( "checkpoint_a|checkpoint_b|checkpoint_b2|checkpoint_b3|checkpoint_bridge|checkpoint_c|checkpoint_crash|checkpoint_d|checkpoint_gas_station|bridge_origin|escape_obj|escaped|AC130_crash_start|AC130_crash_end|bombzone|hq_hardpoint|heli_attack_area", "|" );
	for ( i = 0; i < preferred.size; i++ )
	{
		ents = getEntArray( preferred[i], "targetname" );
		if ( ents.size > 0 && isDefined( ents[0].origin ) )
		{
			node = spawnStruct();
			node.origin = ents[0].origin;
			node.angles = ( 0, 0, 0 );
			if ( isDefined( ents[0].angles ) )
				node.angles = ents[0].angles;
			route[route.size] = node;
		}
	}
	if ( route.size == 0 )
	{
		foreach ( cn in strTok( "mp_tdm_spawn_allies_start|mp_tdm_spawn|mp_dm_spawn|info_player_start|mp_global_intermission", "|" ) )
		{
			ents = getEntArray( cn, "classname" );
			for ( j = 0; j < ents.size; j++ )
			{
				node = spawnStruct();
				node.origin = ents[j].origin;
				node.angles = ( 0, 0, 0 );
				if ( isDefined( ents[j].angles ) )
					node.angles = ents[j].angles;
				route[route.size] = node;
			}
		}
	}
	if ( route.size == 0 )
	{
		node = spawnStruct();
		node.origin = ( 0, 0, 64 );
		node.angles = ( 0, 0, 0 );
		route[0] = node;
	}
	return route;
}

reach( task )
{
	name = "_goto_target_" + task.id;
	hasVolume = isDefined( level.zhunt_route_volumes[name] );
	while ( !level.gameEnded && !level.zhunt_travelling )
	{
		if ( hasVolume && isDefined( level.zhunt_route_seen[name] ) )
			return true;
		if ( !hasVolume && isDefined( task.origin ) )
		{
			foreach ( player in level.players )
			{
				if ( isDefined( player ) && player.sessionstate == "playing" &&
					isAlive( player ) && distance( player.origin, task.origin ) <= 240 )
					return true;
			}
		}
		wait( 0.1 );
	}
	return false;
}

// These are interaction mechanics, not the player's long farming pauses in
// the recording. A finished defense releases its authored collision blockers.
defend( task )
{
	if ( task.parameters.size < 1 )
		return false;
	seconds = float( task.parameters[0] );
	radius = 0;
	if ( task.kind == "domination" )
	{
		if ( task.parameters.size < 2 )
			return false;
		radius = float( task.parameters[0] );
		seconds = float( task.parameters[1] );
	}
	interactionOrigin = task.origin;
	protege = undefined;
	syntheticProtege = false;
	if ( task.kind == "protect" )
	{
		if ( task.parameters.size < 2 )
			return false;
		protege = entityWithNote( "protege_" + task.id );
		if ( !isDefined( protege ) )
		{
			protege = spawn( "script_model", task.origin );
			if ( codol_isModelMounted( "com_plasticcase_beige_big" ) )
				protege setModel( "com_plasticcase_beige_big" );
			else
				protege setModel( "tag_origin" );
			syntheticProtege = true;
		}
		interactionOrigin = protege.origin;
	}
	if ( task.kind != "obstacle" && !interact( interactionOrigin, task.kind ) )
		return false;
	if ( isDefined( level.zhunt_beforeDefense ) && ![[level.zhunt_beforeDefense]]( task ) )
		return false;
	if ( task.kind == "protect" )
	{
		level.zhunt_defend_target = protege;
		level.zhunt_defend_target.health = int( task.parameters[1] );
		level.zhunt_defend_target.zhunt_maxhealth = level.zhunt_defend_target.health;
		level.zhunt_defend_target setCanDamage( true );
		level.zhunt_defend_target thread protectDamage( task );
	}
	maps\mp\gametypes\_zhunt_mission::startProgress( seconds );
	if ( isDefined( level.zhunt_defenseStarted ) )
		[[level.zhunt_defenseStarted]]( task );
	while ( !level.gameEnded && !level.zhunt_travelling )
	{
		if ( task.kind == "domination" )
		{
			occupied = false;
			foreach ( player in level.players )
			{
				if ( player.sessionstate == "playing" && distance( player.origin, task.origin ) <= radius )
					occupied = true;
			}
			maps\mp\gametypes\_zhunt_mission::setRunning( occupied );
		}
		if ( maps\mp\gametypes\_zhunt_mission::tick() )
			break;
		wait( 0.1 );
	}
	if ( isDefined( level.zhunt_defend_target ) )
	{
		level.zhunt_defend_target notify( "zhunt_protect_complete" );
		level.zhunt_defend_target setCanDamage( false );
		if ( syntheticProtege )
			level.zhunt_defend_target delete();
		level.zhunt_defend_target = undefined;
	}
	if ( level.gameEnded || level.zhunt_travelling )
		return false;

	return true;
}

protectDamage( task )
{
	self endon( "zhunt_protect_complete" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "damage", damage, attacker );
		// G_Damage subtracts entity.health before the damage notify. Do not
		// apply it a second time; restore friendly fire on this objective.
		if ( isDefined( attacker ) && isPlayer( attacker ) )
		{
			self.health = int( min( self.zhunt_maxhealth, self.health + damage ) );
			continue;
		}
		maps\mp\gametypes\_zhunt_hud::setProgress( task.kind, task.percent, true );
		if ( self.health <= 0 )
		{
			level notify( "zhunt_story_event", task.fail_event );
			maps\mp\gametypes\_zhuntmode::finish( false, "protect_destroyed" );
			return;
		}
	}
}

interact( origin, kind )
{
	// The player use handler gives this objective priority over nearby shops
	// and vehicle services. One press releases the objective for the party.
	level.zhunt_use_hint = "PLATFORM_HOLD_TO_USE";
	if ( kind == "protect" ) level.zhunt_use_hint = "ZHUNT_PROTEGE_HINT";
	level.zhunt_use_task = spawnStruct();
	level.zhunt_use_origin = origin;
	while ( isDefined( level.zhunt_use_origin ) && !level.gameEnded && !level.zhunt_travelling )
		wait( 0.05 );
	return !level.gameEnded && !level.zhunt_travelling;
}

boss( task )
{
	maps\mp\gametypes\_zhunt_result::endRoute();
	// The restored table specifies 30s preparation for both maps. The older
	// video shows 20s in the second map; keep this build's authored value.
	deadline = getTime() + task.preparation * 1000;
	level.zhunt_deadline = deadline + task.time_limit * 1000;
	if ( task.preparation > 0 )
		maps\mp\gametypes\_zhunt_hud::showBossPreparation( deadline );
	if ( level.zhunt_stage_finished || level.gameEnded || task.parameters.size == 0 )
		return false;
	if ( isDefined( level.zhunt_boss_intro_seconds ) && level.zhunt_boss_intro_seconds > 0 )
	{
		maps\mp\gametypes\_zhunt_hud::clearObjectiveMarker();
		level.zhunt_cinematic = true;
		if ( isDefined( level.zhunt_boss_intro_dialogue ) )
			level thread [[level.zhunt_boss_intro_dialogue]]();
		foreach ( player in level.players )
		{
			player freezeControls( true );
			player thread maps\mp\gametypes\_zhunt_hud::openBossIntro( "" );
		}
		wait( level.zhunt_boss_intro_seconds );
		if ( !enterBossArena() )
		{
			maps\mp\gametypes\_zhuntmode::finish( false, "missing_boss_entry" );
			return false;
		}
		if ( isDefined( level.zhunt_boss_scene ) )
			[[level.zhunt_boss_scene]]( task );
		foreach ( player in level.players )
			player maps\mp\gametypes\_zhunt_hud::closeBossIntro();
		foreach ( player in level.players )
			player freezeControls( false );
		level.zhunt_cinematic = false;
	}
	if ( level.gameEnded )
		return false;
	level.zhunt_deadline = getTime() + task.time_limit * 1000;
	actor = maps\mp\gametypes\_zhunt_enemies::spawnBoss( task.parameters[0], task.origin, task.point.angles );
	if ( !isDefined( actor ) )
	{
		maps\mp\gametypes\_zhuntmode::finish( false, "boss_spawn_failed" );
		return false;
	}
	maps\mp\gametypes\_zhunt_result::beginBoss( actor );
	while ( isDefined( actor ) && actor.health > 0 && !level.gameEnded )
		wait( 0.1 );
	return !level.gameEnded;
}

enterBossArena()
{
	points = getEntArray( level.zhunt_boss_entry_target, "targetname" );
	if ( points.size < 6 )
	{
		points = [];
		if ( isDefined( level.zhunt_task ) && isDefined( level.zhunt_task.point ) )
			points[0] = level.zhunt_task.point;
		else if ( isDefined( level.zhunt_fallback_route ) && level.zhunt_fallback_route.size > 0 )
			points[0] = level.zhunt_fallback_route[level.zhunt_fallback_route.size - 1];
		if ( points.size == 0 )
			return false;
	}
	checkpoint( points[0].origin );
	// The preparation timer runs outside. Switch respawns with the party.
	if ( level.zhunt_chapter == 1 )
		level.zhunt_task.arena_starts = points;
	index = 0;
	foreach ( player in level.players )
	{
		if ( player.sessionstate != "playing" )
			continue;
		point = points[index % points.size];
		player setOrigin( point.origin );
		if ( isDefined( point.angles ) )
			player setPlayerAngles( point.angles );
		index++;
	}
	maps\mp\gametypes\_zhunt_enemies::checkpointReached();
	return true;
}

checkpoint( origin )
{
	points = structs( "player_respawn_point", "targetname" );
	nearest = undefined;
	best = 999999;
	foreach ( point in points )
	{
		d = distance( point.origin, origin );
		if ( d < best )
		{
			nearest = point;
			best = d;
		}
	}
	if ( isDefined( nearest ) )
		level.zhunt_checkpoint = nearest;
}

structs( name, field )
{
	result = [];
	if ( !isDefined( level.struct ) )
		return result;
	foreach ( point in level.struct )
	{
		if ( field == "targetname" && isDefined( point.targetname ) && point.targetname == name )
			result[result.size] = point;
		if ( field == "script_noteworthy" && isDefined( point.script_noteworthy ) && point.script_noteworthy == name )
			result[result.size] = point;
	}
	return result;
}

// script_* values live in dynamic script fields, while native getEnt's
// field search only accepts registered native string fields.
entityWithNote( name )
{
	foreach ( entity in getEntArray() )
		if ( isDefined( entity.script_noteworthy ) && entity.script_noteworthy == name )
			return entity;
	return undefined;
}

zoneTriggers()
{
	// trigger_once frees itself after touch; listeners must exist at level
	// start, including for players who reach a route point ahead of the task.
	foreach ( classname in strTok( "trigger_once|trigger_multiple", "|" ) )
	{
		foreach ( volume in getEntArray( classname, "classname" ) )
		{
			if ( !isDefined( volume.script_noteworthy ) )
				continue;
			name = volume.script_noteworthy;
			if ( isSubStr( name, "_goto_target_" ) )
			{
				level.zhunt_route_volumes[name] = true;
				volume thread routeTrigger();
			}
			if ( isDefined( level.zhunt_zone_events[name] ) && !isSubStr( name, "_not_use" ) )
				volume thread zoneTrigger();
		}
	}
}

routeTrigger()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isPlayer( player ) || player.sessionstate != "playing" )
			continue;
		level.zhunt_route_seen[self.script_noteworthy] = true;
		return;
	}
}

zoneTrigger()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isPlayer( player ) || player.sessionstate != "playing" )
			continue;
		maps\mp\gametypes\_zhunt_enemies::activate( self.script_noteworthy, self.origin );
		return;
	}
}
