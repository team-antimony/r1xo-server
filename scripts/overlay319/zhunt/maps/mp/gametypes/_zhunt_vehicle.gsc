// SPDX-License-Identifier: AGPL-3.0-or-later
// Original VehicleDef, spawners, path nodes, model and grinder animation.
// Mission-to-stop bindings and grinder contact damage are reconstructed.
init()
{
	level.zhunt_vehicle = undefined;
	level.zhunt_grinder = undefined;
	level.zhunt_vehicle_started = [];
	level.zhunt_vehicle_completed = [];
	level.zhunt_vehicle_running = false;
	level.zhunt_grinder_active = false;
	if ( !chapterOneMap() ) return;
	maps\mp\gametypes\_zhunt_vehicle_support::init();
	precacheVehicle( "roadblock" );
	precacheModel( "vehicle_roadblock" );
	precacheModel( "cyborg_apc_grinder_01" );
	precacheMpAnim( "evac_btr_grinder_loop" );
}

chapterOneMap()
{
	map = getDvar( "mapname" );
	return map == "mp_deathmarch_chap1" || map == "mp_deathmarch_chap1_b";
}

start()
{
	if ( !chapterOneMap() || isDefined( level.zhunt_vehicle ) ) return;
	spawner = getEnt( "evac_deathmarch_vehicle", "targetname" );
	if ( !isDefined( spawner ) || !isSpawner( spawner ) )
	{
		codolPrintLn( "ZHUNT vehicle missing original roadblock spawner" );
		return;
	}
	vehicle = spawner vehicle_dospawn();
	if ( !isDefined( vehicle ) ) return;
	vehicle makeVehicleUnusable();
	level.zhunt_vehicle = vehicle;
	level.zhunt_vehicle_running = true;
	grinder = spawn( "script_model", vehicle getTagOrigin( "tag_grinder" ) );
	grinder setModel( "cyborg_apc_grinder_01" );
	// Original grinder root tag_grinder is (0,0,0); its matching roadblock
	// tag is (163.1286,-0.3114,34.1119) in the vehicle bind pose.
	grinder linkTo( vehicle, "tag_grinder", (0,0,0), (0,0,0) );
	level.zhunt_grinder = grinder;
	vehicle thread playerContacts();
	if ( getDvar( "mapname" ) == "mp_deathmarch_chap1_b" )
		level thread cityRoute( spawner.target );
	else
	{
		level thread route( spawner.target );
		level thread grinderContacts();
	}
	codolPrintLn( "ZHUNT vehicle original roadblock ready" );
}

missionStarted( id, kind )
{
	level.zhunt_vehicle_started[id] = true;
	if ( kind == "boss" && getDvar( "mapname" ) == "mp_deathmarch_chap1_b" )
		level thread titanSupport();
}

missionCompleted( id, kind )
{
	level.zhunt_vehicle_completed[id] = true;
}

titanSupport()
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	while ( !isDefined( level.zhunt_boss ) ) wait( 0.1 );
	boss = level.zhunt_boss;
	boss endon( "death" );

	// The escort route ends on the other side of town. The arena has its own
	// roadblock spawner and three-node approach with an authored stop.
	spawner = getEnt( "evac_deathmarch_vehicle_boss", "targetname" );
	if ( !isDefined( spawner ) || !isSpawner( spawner ) ) return;
	first = getVehicleNode( spawner.target, "targetname" );
	last = getVehicleNode( "pf3212_auto32", "targetname" );
	if ( !isDefined( first ) || !isDefined( last ) ) return;
	truck = spawner vehicle_dospawn();
	if ( !isDefined( truck ) ) return;
	level.zhunt_boss_support_vehicle = truck;
	truck makeVehicleUnusable();
	truck startPath( first );
	truck thread playerContacts();
	truck vehicle_setspeed( first.speed, 12.55, 12.55 );
	level thread parkTitanSupport( truck, last );

	thresholds = strTok( "85|55|25", "|" );
	calls = strTok( "ZH_ojo_cant_live_without_me|ZH_ojo_additional_41|ZH_ojo_taste_my_missle", "|" );
	for ( wave = 0; wave < thresholds.size; wave++ )
	{
		// Check each threshold in order so a burst can cross several without
		// dropping a wave or firing overlapping salvos from the same truck.
		while ( boss.health * 100 > boss.zhunt_maxhp * int( thresholds[wave] ) ) wait( 0.1 );
		row = tableLookup( level.zhunt_story_table, 2, calls[wave], 0 );
		if ( row != "" && !isDefined( level.zhunt_dialogue_seen[row] ) )
		{
			maps\mp\gametypes\_zhunt_story::queue( row );
			level waittill( "zhunt_dialogue_finished_" + row );
		}
		while ( isDefined( truck ) && !isDefined( truck.zhunt_support_parked ) ) wait( 0.1 );
		if ( !isDefined( truck ) ) return;
		maps\mp\gametypes\_zhunt_vehicle_support::fireTitanSalvo( truck, boss );
	}
}

parkTitanSupport( truck, last )
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	while ( isDefined( truck ) && distance2d( truck.origin, last.origin ) > 40 ) wait( 0.1 );
	if ( !isDefined( truck ) ) return;
	truck vehicle_setspeed( 0, 12.55, 999 );
	truck.zhunt_support_parked = true;
}

// The city escort ends at pf3212_auto28 by the M2 street exit.
cityRoute( firstName )
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	first = getVehicleNode( firstName, "targetname" );
	if ( !isDefined( first ) ) return;
	vehicle = level.zhunt_vehicle;
	last = getVehicleNode( "pf3212_auto28", "targetname" );
	if ( !isDefined( last ) ) return;
	vehicle startPath( first );
	level thread escortPace( first.speed, "2" );
	// At reached_end_node the native path hands the hull back to idle
	// physics, which lifts this APC through the street. Brake on the
	// last segment so its original four wheel contacts still plant it.
	while ( distance2d( vehicle.origin, last.origin ) > 40 ) wait( 0.1 );
	level notify( "zhunt_escort_leg_finished" );
	vehicle vehicle_setspeed( 0, 12.55, 999 );
	level.zhunt_vehicle_running = false;
}

escortPace( speed, finishMission )
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	level endon( "zhunt_escort_leg_finished" );
	vehicle = level.zhunt_vehicle;
	moving = false;
	driveSpeed( 0 );
	while ( finishMission == "" || !isDefined( level.zhunt_vehicle_completed[finishMission] ) )
	{
		escorted = false;
		foreach ( player in level.players )
		{
			if ( player.sessionstate != "playing" || !isAlive( player ) || player.laststand ) continue;
			if ( distanceSquared( player.origin, vehicle.origin ) <= 800 * 800 )
			{
				escorted = true;
				break;
			}
		}
		if ( moving != escorted )
		{
			if ( escorted ) driveSpeed( speed );
			else vehicle vehicle_setspeed( 0, 12.55, 60 );
			moving = escorted;
		}
		wait( 0.1 );
	}
	if ( !moving ) driveSpeed( speed );
}

revivePoint( truck )
{
	// Preparation starts before the team is teleported into the arena.
	if ( isDefined( level.zhunt_task ) && level.zhunt_task.kind == "boss" ) return undefined;
	yaw = truck.angles[1];
	forward = anglesToForward( ( 0, yaw, 0 ) );
	right = anglesToRight( ( 0, yaw, 0 ) );
	// Start behind the moving hull or on either side of it.
	offsets = [];
	offsets[0] = forward * -280;
	offsets[1] = right * 220;
	offsets[2] = right * -220;
	offsets[3] = forward * -380;
	offsets[4] = offsets[1] - forward * 215;
	offsets[5] = offsets[2] - forward * 215;
	for ( i = 0; i < offsets.size; i++ )
	{
		offset = offsets[( i + self getEntityNumber() ) % offsets.size];
		point = self maps\mp\gametypes\_zhunt_player::standingSpawnPoint( truck.origin + offset + ( 0, 0, 56 ), 128, yaw );
		if ( isDefined( point ) ) return point;
	}
	return undefined;
}

route( firstName )
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	first = getVehicleNode( firstName, "targetname" );
	if ( !isDefined( first ) ) return;
	level.zhunt_vehicle startPath( first );
	level thread escortPace( first.speed, "" );
	stopAt( "pf2451_auto600" );
	waitMission( "2", false );
	resume( first.speed );
	stopAt( "pf2451_auto549" );
	grinderOn();
	waitMission( "2", true );
	grinderOff();
	resume( first.speed );
	stopAt( "pf2451_auto555" );
	while ( !level.zhunt_generator_depart ) wait( 0.05 );
	// Continue the same vehicle onto the second original spawner's path.
	// Do not duplicate the vehicle or teleport to that spawner.
	nextSpawner = getEnt( "evac_deathmarch_vehicle_after_gen", "targetname" );
	if ( !isDefined( nextSpawner ) ) return;
	second = getVehicleNode( nextSpawner.target, "targetname" );
	if ( !isDefined( second ) ) return;
	level.zhunt_vehicle startPath( second );
	driveSpeed( second.speed );
	// Regroup beyond the generator gate. The M7 trigger is further down
	// this road, so an escort following the truck cannot release it there.
	stopAt( "pf2451_auto560" );
	while ( level.zhunt_cinematic ) wait( 0.05 );
	waitForEscort( "7" );
	resume( 0 );
	level thread escortPace( second.speed, "" );
	stopAt( "pf2451_auto584" );
	// M11 is at this roadblock; M12 is beyond it at the crash site.
	waitForEscort( "11" );
	resume( second.speed );
	level.zhunt_vehicle waittill( "reached_end_node" );
	level.zhunt_vehicle_running = false;
}

stopAt( name )
{
	node = getVehicleNode( name, "targetname" );
	if ( !isDefined( node ) ) return;
	node waittill( "trigger", vehicle );
	if ( vehicle != level.zhunt_vehicle ) return;
	level notify( "zhunt_escort_leg_finished" );
	// Keep the wheel contacts and heading on the active path. Most of the
	// authored stop nodes carry the same editor yaw, even after a 90° turn.
	vehicle attachPath( node );
	level.zhunt_vehicle_stop = name;
	codolPrintLn( "ZHUNT vehicle stop " + name );
}

waitMission( id, completed )
{
	for ( ;; )
	{
		if ( completed && isDefined( level.zhunt_vehicle_completed[id] ) ) return;
		if ( !completed && isDefined( level.zhunt_vehicle_started[id] ) ) return;
		wait( 0.1 );
	}
}

driveSpeed( speed )
{
	// Original roadblock accel 220.880005 inches/s^2 = 12.55 mph/s.
	// Pace the escort for players fighting on foot. Preserve slower nodes,
	// stops and the separate timed support truck at the Titan encounter.
	if ( speed > 6 ) speed = 6;
	level.zhunt_vehicle vehicle_setspeed( speed, 12.55, 12.55 );
}

waitForEscort( routeId )
{
	// Keep driving if the party already passed this stretch before the APC.
	while ( !isDefined( level.zhunt_vehicle_completed[routeId] ) )
	{
		foreach ( player in level.players )
		{
			// Allow room behind the hull for a player following on foot.
			if ( player.sessionstate == "playing" && isAlive( player ) &&
				distanceSquared( player.origin, level.zhunt_vehicle.origin ) <= 384 * 384 )
				return;
		}
		wait( 0.1 );
	}
}

resume( speed )
{
	level.zhunt_vehicle_stop = "";
	driveSpeed( speed );
	level.zhunt_vehicle startPath();
}

grinderOn()
{
	if ( !isDefined( level.zhunt_grinder ) || level.zhunt_grinder_active ) return;
	level.zhunt_grinder_active = true;
	level.zhunt_grinder scriptModelPlayAnim( "evac_btr_grinder_loop" );
	level.zhunt_grinder playLoopSound( "zhunt_crystal_cutting_grinder_lp" );
}

grinderOff()
{
	level.zhunt_grinder_active = false;
	if ( !isDefined( level.zhunt_grinder ) ) return;
	level.zhunt_grinder scriptModelClearAnim();
	level.zhunt_grinder stopLoopSound();
}

// Both chapter-one roadblock brushes measure (-93,-61,-1)..(161,61,137).
// The path mover can carry a client on its nose indefinitely. Only a moving
// front pushes. Parked supply panels and the rear stay usable.
playerContacts()
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	// Standing players extend 15 units beyond their origin.
	hull = self getMaxs();
	nose = hull[0] + 15;
	edge = hull[1] + 15;
	for ( ;; )
	{
		before = self.origin;
		wait( 0.05 );
		step = distance2d( self.origin, before );
		if ( step < 0.01 || level.zhunt_cinematic ) continue;
		yaw = ( 0, self.angles[1], 0 );
		forward = anglesToForward( yaw );
		right = anglesToRight( yaw );
		up = anglesToUp( self.angles );
		foreach ( player in common_scripts\_pve_companion::combatants() )
		{
			if ( !isDefined( player ) || player.sessionstate != "playing" || !isAlive( player ) ) continue;
			delta = player.origin - self.origin;
			x = vectorDot( delta, forward );
			y = vectorDot( delta, right );
			z = vectorDot( delta, up );
			if ( x < 0 || x > nose + 8 + step || abs( y ) >= edge + 4 ) continue;
			if ( z <= -70 || z >= hull[2] - 4 || player isLinked() ) continue;
			// Behind the bumper, resolve only an actual overlap.
			if ( x < nose - 10 && ( abs( y ) >= edge || canSpawn( player.origin + ( 0, 0, 1 ) ) ) ) continue;
			player slideFromFront( forward, right, nose - x, edge, y, step );
		}
	}
}

slideFromFront( forward, right, depth, edge, y, step )
{
	embedded = depth > 10;
	sign = 1;
	if ( y < 0 || ( y == 0 && self getEntityNumber() % 2 ) ) sign = -1;
	for ( i = 0; i < 2; i++ )
	{
		dir = right * sign;
		gap = edge + 12 - y * sign;
		dest = self clearExit( dir, gap, embedded );
		if ( isDefined( dest ) )
		{
			// Match the moving bumper while PMove slides us sideways,
			// preserving jumps and any speed already carrying us away.
			// The retained mover also carries the player by one step. Leave
			// room for the lateral slide at the convoy's 25 mph restart.
			forwardRoom = max( 0, 23 - step );
			self pushAlong( forward, min( forwardRoom * 20, step * 24 ) );
			if ( embedded )
				self setOrigin( dest );
			else
				self pushAlong( dir, min( 240, gap * 10 ) );
			return;
		}
		sign *= -1;
	}
	// Neither side is open. Stay ahead and retry as the road widens.
	gap = depth + step + 12;
	dest = self clearExit( forward, gap, embedded );
	if ( !isDefined( dest ) ) return;
	if ( embedded )
		self setOrigin( dest );
	else
		self pushAlong( forward, min( 440, max( 100, step * 30 ) ) );
}

pushAlong( dir, speed )
{
	velocity = self getVelocity();
	add = speed - vectorDot( velocity, dir );
	if ( add > 0 ) self setVelocity( velocity + dir * add );
}

clearExit( dir, gap, embedded )
{
	// Player traces omit bodies. Check the entire lane, including its end.
	foreach ( other in common_scripts\_pve_companion::combatants() )
	{
		if ( !isDefined( other ) || other == self || other.sessionstate != "playing" || !isAlive( other ) ) continue;
		if ( abs( other.origin[2] - self.origin[2] ) >= 70 ) continue;
		along = vectorDot( other.origin - self.origin, dir );
		if ( along > 0 && distance2d( other.origin, self.origin + dir * min( gap + 12, along ) ) < 42 )
			return undefined;
	}

	// Follow the cross-slope in short standing sweeps. The city arena
	// approach drops more than one step across the width of the vehicle.
	// Inside the brush only the outside landing can be tested for support.
	floor = self.origin;
	while ( gap > 0 )
	{
		stride = min( gap, 40 );
		if ( embedded ) stride = gap;
		from = floor + ( 0, 0, 16 );
		to = from + dir * stride;
		if ( distanceSquared( playerPhysicsTrace( from, to ), to ) > 0.01 ) return undefined;
		floor = playerPhysicsTrace( to, to - ( 0, 0, 34 ) );
		drop = to[2] - floor[2];
		if ( drop < 1 || drop > 33 || !canSpawn( floor + ( 0, 0, 1 ) ) ) return undefined;
		gap -= stride;
	}
	return floor;
}

grinderContacts()
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	for ( ;; )
	{
		if ( level.zhunt_grinder_active && isDefined( level.zhunt_grinder ) && isDefined( level.zhunt_enemies ) )
		{
			point = level.zhunt_vehicle getTagOrigin( "tag_grinder" );
			foreach ( actor in level.zhunt_enemies )
			{
				if ( !isDefined( actor ) || actor.health <= 0 ) continue;
				// The original script damage volume is absent from the FF.
				// Reconstructed lethal blade contact uses real damage/kill
				// callbacks; it does not delete enemies as a visual effect.
				if ( distanceSquared( actor.origin + (0,0,32), point ) <= 10000 )
					actor doDamage( actor.health, point, level.zhunt_vehicle, level.zhunt_vehicle, 0, "MOD_CRUSH", 0, "none" );
			}
		}
		wait( 0.1 );
	}
}

freeze()
{
	maps\mp\gametypes\_zhunt_umbrella::stop();
	level notify( "zhunt_vehicle_shutdown" );
	grinderOff();
	// Stop at the current position without reattaching to an old node or
	// removing the vehicle from the chapter-complete camera/background.
	if ( isDefined( level.zhunt_vehicle ) )
		level.zhunt_vehicle vehicle_setspeed( 0, 12.55, 12.55 );
	if ( isDefined( level.zhunt_boss_support_vehicle ) )
		level.zhunt_boss_support_vehicle vehicle_setspeed( 0, 12.55, 12.55 );
	maps\mp\gametypes\_zhunt_vehicle_support::clearAllHealing();
	level.zhunt_vehicle_running = false;
}

shutdown()
{
	freeze();
	if ( isDefined( level.zhunt_grinder ) ) level.zhunt_grinder delete();
	if ( isDefined( level.zhunt_vehicle ) ) level.zhunt_vehicle delete();
	if ( isDefined( level.zhunt_boss_support_vehicle ) ) level.zhunt_boss_support_vehicle delete();
	level.zhunt_grinder = undefined;
	level.zhunt_vehicle = undefined;
	level.zhunt_boss_support_vehicle = undefined;
}
