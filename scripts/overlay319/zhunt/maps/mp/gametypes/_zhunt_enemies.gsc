// SPDX-License-Identifier: AGPL-3.0-or-later
// Original chapter spawn/stat/part tables; attack scheduling is reconstructed.
init()
{
	precacheShader( "white" );
	precacheModel( "tag_origin" );
	mapname = getDvar( "mapname" );
	level.zhunt_ch1_monsters = maps\mp\gametypes\_zhunt_ch1_melee::chapterMap();
	if ( level.zhunt_ch1_monsters )
		maps\mp\gametypes\_zhunt_ch1_elites::precache();
	level.zhunt_enemies = [];
	level.zhunt_bounty_cutoffs = [];
	for ( i = 0; i < 4; i++ )
		level.zhunt_bounty_cutoffs[i] = float( tableLookupByRow( "mp/zhunt_hardness_level.csv", i, 0 ) );
	level.zhunt_spawned_rows = [];
	level.zhunt_spawn_serial = 0;
	if ( mapname == "mp_deathmarch_chap1" )
		level.zhunt_farm_zones = [];
	level.zhunt_spawn_table = "mp/zhunt_zone_spawn_" + getDvar( "mapname" ) + ".csv";
	level thread storyEvents();
	level thread stageFinished();
}

stageFinished()
{
	level waittill( "zhunt_stage_finished" );
	foreach ( actor in level.zhunt_enemies )
		if ( isDefined( actor ) && actor.health > 0 )
			actor retireActor();
}

retireActor()
{
	maps\mp\gametypes\_zhunt_hud::unmarkBoss( self );
	if ( isDefined( self.zhunt_wound_tags ) )
		self maps\mp\gametypes\_zhunt_parts::woundEffects( false );
	self delete();
}

start()
{
	activate( "level_start" );
}

missionStarted( id, kind )
{
	if ( kind == "boss" && isDefined( level.zhunt_farm_road ) )
	{
		level.zhunt_farm_road = false;
		level notify( "zhunt_farm_road_complete" );
	}
}

checkpointReached()
{
	level.zhunt_spawn_serial++;
	foreach ( actor in level.zhunt_enemies )
	{
		// Only remove wave actors behind the whole party. A teammate still in
		// the previous area can finish fighting the enemies nearby.
		if ( isDefined( actor ) && actor.health > 0 && isDefined( actor.zhunt_spawn_row ) &&
			!partyNear( actor.origin, 1800 ) )
			actor retireActor();
	}
}

beginFarmRoad()
{
	// The generator film regroups the whole party outside the gate. End both
	// finite and continuous producers before releasing the previous encounter.
	level notify( "zhunt_farm_generator_complete" );
	clearFarmWaveActors();
	level.zhunt_farm_road = true;
	level thread followFarmRoad();
}

clearFarmWaveActors()
{
	foreach ( actor in level.zhunt_enemies )
		if ( isDefined( actor ) && actor.health > 0 && isDefined( actor.zhunt_spawn_row ) )
			actor delete();
}

partyNear( origin, radius )
{
	foreach ( player in level.players )
		if ( player.sessionstate == "playing" && isAlive( player ) &&
			distanceSquared( player.origin, origin ) <= radius * radius )
			return true;
	return false;
}

// A scout can cross several brushes while a teammate is still fighting at
// the gate. Both groups share the 24 slots. Reassign a distant pursuer only
// if the other group cannot see it; actors already in contact keep fighting.
farmSpawnSlot( zone )
{
	if ( !isDefined( zone ) || level.players.size <= 1 )
		return liveCount() < 24;
	nearby = 0;
	playing = 0;
	foreach ( player in level.players )
	{
		if ( player.sessionstate != "playing" || !isAlive( player ) ) continue;
		playing++;
		if ( distanceSquared( player.origin, zone.origin ) <= 1500 * 1500 )
			nearby++;
	}
	if ( !nearby ) return false;
	if ( nearby == playing ) return liveCount() < 24;
	live = 0;
	localCount = 0;
	pursuers = [];
	foreach ( actor in level.zhunt_enemies )
	{
		if ( !isDefined( actor ) || actor.health <= 0 ) continue;
		live++;
		if ( !isDefined( actor.zhunt_farm_zone ) || !isDefined( actor.zhunt_target ) ) continue;
		slot = actor.zhunt_target getEntityNumber();
		if ( !isDefined( pursuers[slot] ) ) pursuers[slot] = 0;
		pursuers[slot]++;
		if ( distanceSquared( actor.zhunt_target.origin, zone.origin ) <= 1500 * 1500 )
			localCount++;
	}
	if ( localCount * playing >= 24 * nearby ) return false;
	if ( live < 24 ) return true;
	spare = undefined;
	farthest = 700 * 700;
	foreach ( actor in level.zhunt_enemies )
	{
		if ( !isDefined( actor ) || actor.health <= 0 || !isDefined( actor.zhunt_farm_zone ) ||
			!isDefined( actor.zhunt_target ) ) continue;
		slot = actor.zhunt_target getEntityNumber();
		if ( pursuers[slot] * playing <= 24 ||
			distanceSquared( actor.zhunt_target.origin, zone.origin ) <= 1500 * 1500 ) continue;
		d = distanceSquared( actor.origin, actor.zhunt_target.origin );
		if ( d > farthest && actor canRecyclePursuer() )
		{
			spare = actor;
			farthest = d;
		}
	}
	if ( !isDefined( spare ) ) return false;
	spare delete();
	return liveCount() < 24;
}

canRecyclePursuer()
{
	foreach ( player in level.players )
	{
		if ( player.sessionstate != "playing" || !isAlive( player ) ) continue;
		if ( distanceSquared( player.origin, self.origin ) <= 700 * 700 ||
			bulletTracePassed( player getEye(), self.origin + ( 0, 0, 32 ), false, player ) )
			return false;
	}
	return true;
}

followFarmRoad()
{
	level endon( "zhunt_farm_road_complete" );
	level endon( "zhunt_stage_finished" );
	level endon( "game_ended" );
	while ( !level.zhunt_travelling )
	{
		// Brush centers stay fixed even after a one-shot trigger is freed.
		// Keep pursuers farther from their brush if a player is still nearby.
		foreach ( zone in level.zhunt_farm_zones )
			zone.active = partyNear( zone.origin, 1500 );
		foreach ( actor in level.zhunt_enemies )
		{
			if ( isDefined( actor ) && actor.health > 0 && isDefined( actor.zhunt_farm_zone ) &&
				!actor.zhunt_farm_zone.active && !partyNear( actor.origin, 1800 ) )
				actor delete();
		}
		wait( 0.5 );
	}
}

storyEvents()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "zhunt_story_event", event );
		activate( event );
	}
}

activate( event, triggerOrigin )
{
	if ( !isDefined( event ) || level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
		return;
	if ( isDefined( level.zhunt_titan_arena ) && event != "finalboss_summon" )
		return;
	summon = event == "miniboss_summon" || event == "finalboss_summon";
	zone = undefined;
	if ( isDefined( level.zhunt_farm_zones ) && isDefined( triggerOrigin ) &&
		( isSubStr( event, "street_" ) || isSubStr( event, "_farm2_" ) ) )
	{
		if ( isDefined( level.zhunt_farm_zones[event] ) ||
			( isDefined( level.zhunt_farm_road ) && !level.zhunt_farm_road ) )
			return;
		zone = spawnStruct();
		zone.origin = triggerOrigin;
		zone.active = isDefined( level.zhunt_farm_road );
		level.zhunt_farm_zones[event] = zone;
	}
	else if ( isDefined( level.zhunt_farm_road ) && !summon )
		return;
	for ( row = 0; row < 512; row++ )
	{
		name = tableLookupByRow( level.zhunt_spawn_table, row, 0 );
		if ( name == "" )
			break;
		if ( name == "miniboss" || name == "finalboss" )
			continue; // Chapter flow owns the single Boss spawn/intro.
		if ( tableLookupByRow( level.zhunt_spawn_table, row, 5 ) != event ||
			( !summon && isDefined( level.zhunt_spawned_rows[row] ) ) )
			continue;
		level.zhunt_spawned_rows[row] = true;
		level thread spawnRow( row, level.zhunt_spawn_serial, summon, zone, triggerOrigin );
	}
}

points( name )
{
	result = [];
	if ( isDefined( level.struct ) )
		foreach ( point in level.struct )
			if ( isDefined( point.targetname ) && point.targetname == name )
				result[result.size] = point;
	if ( result.size == 0 )
		result = getEntArray( name, "targetname" );
	if ( result.size == 0 && isDefined( level.zhunt_fallback_route ) && level.zhunt_fallback_route.size > 0 )
		return level.zhunt_fallback_route;
	return result;
}

standingClear( origin )
{
	// Check each direction: a trace that exits a solid start can still
	// finish. The upward sweep leaves headroom for the taller actor hull.
	end = origin + ( 0, 0, 4 );
	return playerPhysicsTrace( origin, end ) == end && playerPhysicsTrace( end, origin ) == origin;
}

spawnOrigin( origin, point )
{
	if ( level.zhunt_ch1_monsters && level.zhunt_stage == 1 && isDefined( point ) &&
		isDefined( point.targetname ) && point.targetname == "appear_zom_parkinglot_3" )
		origin = parkingLotSpawnOrigin( origin );
	if ( !isDefined( origin ) )
		return undefined;
	if ( standingClear( origin ) )
		return origin;
	if ( isDefined( point ) && isDefined( point.zhunt_spawn_fallback ) && standingClear( point.zhunt_spawn_fallback ) )
		return point.zhunt_spawn_fallback;
	if ( !isDefined( level.zhunt_spawn_waypoints ) )
		level.zhunt_spawn_waypoints = codol_getWalkableWaypoints();
	best = undefined;
	bestDistance = 192 * 192;
	foreach ( waypoint in level.zhunt_spawn_waypoints )
	{
		d = distanceSquared( origin, waypoint );
		if ( d >= bestDistance || abs( waypoint[2] - origin[2] ) > 72 )
			continue;
		start = waypoint + ( 0, 0, 4 );
		if ( !standingClear( start ) )
			continue;
		bottom = waypoint - ( 0, 0, 24 );
		floor = playerPhysicsTrace( start, bottom );
		if ( floor == bottom || floor == start )
			continue;
		floor += ( 0, 0, 1 );
		if ( !standingClear( floor ) )
			continue;
		best = floor;
		bestDistance = d;
	}
	if ( isDefined( point ) && isDefined( best ) )
		point.zhunt_spawn_fallback = best;
	return best;
}

parkingLotSpawnOrigin( origin )
{
	// The east pair overlooked the lower wall pocket. Start them on the
	// authored parking-lot path rather than the lip above it.
	if ( origin[0] > -43000 )
	{
		waypoint = ( -43032.6, 17543.4, -194 );
		if ( origin[0] > -42920 )
			waypoint = ( -42975.5, 17458.9, -194 );
	}
	else
	{
		bottom = origin - ( 0, 0, 48 );
		if ( playerPhysicsTrace( origin, bottom ) != bottom )
			return origin;
		// The west point without a nearby floor has its own path node.
		waypoint = ( -43617.5, 17797.9, -194 );
	}
	bottom = waypoint - ( 0, 0, 48 );
	floor = playerPhysicsTrace( waypoint, bottom );
	if ( floor == bottom || floor == waypoint )
		return undefined;
	return floor + ( 0, 0, 1 );
}

liveCount()
{
	count = 0;
	foreach ( actor in level.zhunt_enemies )
		if ( isDefined( actor ) && actor.health > 0 )
			count++;
	return count;
}

rowLiveCount( row )
{
	count = 0;
	foreach ( actor in level.zhunt_enemies )
		if ( isDefined( actor ) && actor.health > 0 && isDefined( actor.zhunt_spawn_row ) && actor.zhunt_spawn_row == row )
			count++;
	return count;
}

chapterModelAvailable( id )
{
	classname = tableLookup( "mp/zhunt_zombie_stats.csv", 0, id, 1 );
	map = getDvar( "mapname" );
	if ( map == "mp_deathmarch_chap1" )
		return id != "1022" && id != "1122" && classname != "actor_zombie_human_worker" &&
			classname != "actor_zombie_goliath_coliseum" && classname != "actor_zombie_dog_breath_weapon";
	if ( map == "mp_deathmarch_chap1_b" )
		return classname != "actor_zombie_civ_female" && classname != "actor_zombie_goliath_island";
	return true;
}

spawnPool( row )
{
	ids = strTok( tableLookupByRow( level.zhunt_spawn_table, row, 1 ), "|" );
	// The farm tables list the city worker beside a civilian. The chapter A
	// client has neither worker XModel nor NCS model index. Keep every other
	// pool entry, including duplicate weights, and keep the authored quota.
	available = [];
	for ( i = 0; i < ids.size; i++ )
		if ( chapterModelAvailable( ids[i] ) )
			available[available.size] = ids[i];
	return available;
}

spawnRow( row, serial, summon, zone, triggerOrigin )
{
	if ( !summon )
		level endon( "zhunt_city_waves_finished" );
	if ( isDefined( zone ) )
		level endon( "zhunt_farm_road_complete" );
	else if ( isDefined( level.zhunt_farm_zones ) && !summon )
		level endon( "zhunt_farm_generator_complete" );
	ids = spawnPool( row );
	spawnGroup = tableLookupByRow( level.zhunt_spawn_table, row, 4 );
	locations = points( spawnGroup );
	breachWave = isDefined( level.zhunt_office_door ) && spawnGroup == "appear_zom_office_10";
	if ( ids.size == 0 || locations.size == 0 )
		return;
	count = int( tableLookupByRow( level.zhunt_spawn_table, row, 2 ) );
	total = int( tableLookupByRow( level.zhunt_spawn_table, row, 6 ) );
	interval = float( tableLookupByRow( level.zhunt_spawn_table, row, 3 ) );
	limit = int( tableLookupByRow( level.zhunt_spawn_table, row, 7 ) );
	if ( summon )
		total = count;
	if ( limit <= 0 )
		limit = 24;
	if ( interval <= 0 )
		interval = 1;
	// Inferred from repeated original rows: col3 batch interval, col6 total
	// (empty = continuous), col7 live cap. Consumer semantics remain to be
	// verified. Roadside rows follow the party across objective checkpoints.
	for ( made = 0; ( total <= 0 || made < total ) && !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished; )
	{
		oldEncounter = !isDefined( zone ) && serial != level.zhunt_spawn_serial;
		if ( oldEncounter && ( total <= 0 || ( isDefined( triggerOrigin ) && !partyNear( triggerOrigin, 1800 ) ) ) )
			return;
		// The checkpoint's door breaker belongs to this row's total. Admit it
		// even while the preceding street waves occupy the 24 pursuit slots.
		breakDoor = breachWave && made == 0 && isDefined( level.zhunt_office_door );
		if ( ( isDefined( zone ) && !zone.active ) || rowLiveCount( row ) >= limit ||
			( !breakDoor && !farmSpawnSlot( zone ) ) )
		{
			wait( 0.5 );
			continue;
		}
		// Death animations still own allocator slots after liveCount drops.
		// Retry this same member, yielding one free slot to story actors.
		freeSlots = codol_freeSurvivalActorSlots();
		if ( freeSlots <= 0 || ( freeSlots == 1 && !breakDoor && !summon ) )
		{
			wait( 0.25 );
			continue;
		}
		point = locations[made % locations.size];
		if ( oldEncounter && !partyNear( point.origin, 1800 ) )
			return;
		origin = spawnOrigin( point.origin, point );
		for ( offset = 1; !isDefined( origin ) && offset < locations.size; offset++ )
		{
			point = locations[( made + offset ) % locations.size];
			if ( oldEncounter && !partyNear( point.origin, 1800 ) ) continue;
			origin = spawnOrigin( point.origin, point );
		}
		if ( !isDefined( origin ) )
		{
			wait( 0.5 );
			continue;
		}
		actor = spawnID( ids[randomInt( ids.size )], origin, point.angles );
		if ( isDefined( actor ) )
		{
			actor.zhunt_spawn_row = row;
			if ( breakDoor )
				level.zhunt_office_door thread [[level.zhunt_office_breach]]( actor );
			if ( isDefined( zone ) )
				actor.zhunt_farm_zone = zone;
			made++;
		}
		else if ( breachWave || isDefined( zone ) || ( summon && isDefined( level.zhunt_farm_road ) ) )
		{
			// A native slot can stay occupied briefly by a dying actor.
			wait( 0.5 );
			continue;
		}
		else
			return;
		if ( count > 0 && made % count == 0 )
			wait( interval );
		else
			wait( 0.1 );
	}
}

precacheActor( model, head )
{
	// The chapter shares AI scripts across maps, but not their model banks.
	map = getDvar( "mapname" );
	if ( map == "mp_deathmarch_chap1" && ( model == "c_zom_human_worker_body" ||
		model == "c_zom_goliath_melee" || model == "zm_cham_breath_weapon_dog" ) ) return;
	if ( map == "mp_deathmarch_chap1_b" && ( model == "zombie_civ_female_A_fullbody" ||
		model == "za_island_goliath_heavy_tourist" ) ) return;
	precacheModel( model );
	if ( isDefined( head ) )
		precacheModel( head );
}

setupActor( species, classname, model, head )
{
	self.type = species;
	self.team = "axis";
	self.zhunt_classname = classname;
	// An aitype can own an elite attack independently of the chapter's other actors.
	self.zhunt_chapter_combat = isDefined( self.zhunt_elite ) || maps\mp\gametypes\_zhunt_ch1_melee::chapterMap();
	self.zhunt_id = tableLookup( "mp/zhunt_zombie_stats.csv", 1, classname, 0 );
	self.zhunt_kind = tableLookup( "mp/zhunt_zombie_stats.csv", 0, self.zhunt_id, 11 );
	self.health = int( tableLookup( "mp/zhunt_zombie_stats.csv", 0, self.zhunt_id, 3 ) );
	self.zhunt_maxhp = self.health;
	self.zhunt_attack_damage = int( tableLookup( "mp/zhunt_zombie_stats.csv", 0, self.zhunt_id, 4 ) );
	self.weapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;
	self.meleeattackdist = 64;
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
	self setModel( model );
	// These addon bodies ship without heads. The companion model shares
	// the actor's skeleton, through the same root attachment as boss meshes.
	if ( isDefined( head ) )
		self attach( head, "", true );
	self.zhunt_attack_cycle = 0;
	self.zhunt_parts = [];
	if ( species == "zhunt_miniboss" || species == "zhunt_finalboss" )
	{
		self.meleeattackdist = 180;
		partCount = 2;
		if ( species == "zhunt_finalboss" )
			partCount = 3;
		for ( i = 0; i < partCount; i++ )
		{
			part = spawnStruct();
			part.index = i;
			part.broken = false;
			part.damage = 0;
			self.zhunt_parts[i] = part;
		}
	}
}

spawnID( id, origin, angles )
{
	if ( !chapterModelAvailable( id ) )
		return undefined;
	classname = tableLookup( "mp/zhunt_zombie_stats.csv", 0, id, 1 );
	if ( classname == "" )
		return undefined;
	spawner = spawnActorSpawner( classname, origin, angles, 1 );
	if ( !isDefined( spawner ) )
		return undefined;
	actor = spawner spawnActor();
	spawner delete();
	if ( !isDefined( actor ) )
		return undefined;
	actor.zhunt_id = id;
	actor.health = int( tableLookup( "mp/zhunt_zombie_stats.csv", 0, id, 3 ) );
	actor.zhunt_maxhp = actor.health;
	actor.zhunt_attack_damage = int( tableLookup( "mp/zhunt_zombie_stats.csv", 0, id, 4 ) );
	if ( level.zhunt_ch1_monsters )
		actor maps\mp\gametypes\_zhunt_ch1_elites::initActor();
	// Spawn rows, the grinder and field equipment iterate this roster. Retire
	// dead or deleted entries at the next spawn, preserving live target order.
	active = [];
	foreach ( existing in level.zhunt_enemies )
		if ( isDefined( existing ) && existing.health > 0 )
			active[active.size] = existing;
	active[active.size] = actor;
	level.zhunt_enemies = active;
	actor thread pursue();
	return actor;
}

enterTitanArena()
{
	// All players have left the streets. End even finite rows sleeping
	// between batches before freeing their slots. No kill or bounty events.
	level.zhunt_titan_arena = true;
	level notify( "zhunt_city_waves_finished" );
	foreach ( actor in level.zhunt_enemies )
	{
		if ( !isDefined( actor ) || actor.health <= 0 ) continue;
		maps\mp\gametypes\_zhunt_combat_hud::clearDeadTarget( actor );
		actor retireActor();
	}
	level.zhunt_enemies = [];
}

spawnBoss( kind, origin, angles )
{
	if ( kind == "miniboss" && isDefined( level.zhunt_farm_road ) )
		clearFarmWaveActors();
	id = "5001";
	if ( kind == "finalboss" )
		id = "5002";
	city = kind == "finalboss" && getDvar( "mapname" ) == "mp_deathmarch_chap1_b";
	if ( city ) enterTitanArena();
	boss = spawnID( id, origin, angles );
	if ( isDefined( boss ) )
	{
		level.zhunt_boss = boss;
		maps\mp\gametypes\_zhunt_hud::markBoss( boss );
		boss thread bossHud();
	}
	return boss;
}

bossHud()
{
	self endon( "death" );
	while ( self.health > 0 && !level.gameEnded && !level.zhunt_travelling )
	{
		maps\mp\gametypes\_zhunt_hud::setBoss( self.zhunt_id, self.health, self.zhunt_maxhp, self.zhunt_parts );
		wait( 0.2 );
	}
}

target()
{
	if ( isDefined( self.zhunt_lure ) ) return undefined;
	best = undefined;
	bestDistance = 999999999;
	if ( isDefined( level.zhunt_defend_target ) && level.zhunt_defend_target.health > 0 )
	{
		if ( !self.zhunt_chapter_combat )
			return level.zhunt_defend_target;
		best = level.zhunt_defend_target;
		bestDistance = distanceSquared( self.origin, best.origin );
	}
	foreach ( player in common_scripts\_pve_companion::combatants() )
	{
		if ( !isDefined( player ) || player.sessionstate != "playing" || !isAlive( player ) )
			continue;
		d = distanceSquared( self.origin, player.origin );
		if ( d < bestDistance )
		{
			best = player;
			bestDistance = d;
		}
	}
	return best;
}

pursue()
{
	self endon( "death" );
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished )
	{
		if ( self maps\mp\gametypes\_zhunt_devices::pursueLure() )
		{
			wait 0.25;
			continue;
		}
		victim = self target();
		if ( isDefined( victim ) )
		{
			self.zhunt_target = victim;
			if ( isPlayer( victim ) )
				self.favoriteenemy = victim;
			else if ( self.zhunt_chapter_combat )
				self.favoriteenemy = undefined;
			self setGoalPos( victim.origin );
			if ( !self.zhunt_chapter_combat && !isPlayer( victim ) && distanceSquared( self.origin, victim.origin ) < 180 * 180 )
			{
				victim.health = max( 0, victim.health - self.zhunt_attack_damage );
				victim notify( "damage", self.zhunt_attack_damage, self );
			}
		}
		wait( 0.5 );
	}
}

combatWallet( actor )
{
	if ( !isDefined( actor ) || !isPlayer( actor ) )
		return undefined;
	payer = actor common_scripts\_pve_companion::walletOwner();
	if ( !isDefined( payer ) || !isDefined( payer.zhunt ) )
		return undefined;
	return payer;
}

damage( inflictor, attacker, amount, flags, means, weapon, point, dir, hitloc, offset )
{
	if ( !isDefined( self.zhunt_id ) || self.health <= 0 || level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
		return;
	shotDamage = amount;
	// Native pain is queued by finishActorDamage; mark support rockets first.
	if ( isDefined( weapon ) && weapon == "remote_vehicle_apc_guided_missile" )
		self.zhunt_support_hit = getTime();
	hardness = maps\mp\gametypes\_zhunt_damage::hit( self, weapon, hitloc );
	if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.zhunt ) )
	{
		amount = int( amount * ( 1 + float( tableLookup( "mp/zhunt_weapon_upgrade.csv", 0, attacker.zhunt.rank, 1 ) ) ) *
			( attacker maps\mp\gametypes\_zhunt_consumables::damageScale() ) *
			( attacker maps\mp\gametypes\_zhunt_weapons::damageScale( weapon, means ) ) );
	}
	else if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.pveOwner ) )
	{
		payer = combatWallet( attacker );
		if ( !isDefined( payer ) )
			return;
		rank = payer.zhunt.rank;
		amount = int( amount * ( 1 + float( tableLookup( "mp/zhunt_weapon_upgrade.csv", 0, rank, 1 ) ) ) *
			( attacker maps\mp\gametypes\_zhunt_weapons::damageScale( weapon, means ) ) );
	}
	amount = int( amount * hardness.body );
	if ( isDefined( self.zhunt_elite ) )
		amount = self maps\mp\gametypes\_zhunt_ch1_elites::filterDamage( amount );
	if ( amount <= 0 )
		return;
	before = self.health;
	self finishActorDamage( inflictor, attacker, amount, flags, means, weapon, point, dir, hitloc, offset );
	actual = max( 0, before - max( 0, self.health ) );
	if ( actual <= 0 )
		return;
	// Count real body damage for score; the original weapon's distinct part
	// multiplier controls armor durability. Overkill cannot add phantom damage.
	if ( hardness.body > 0 )
		self partDamage( hitloc, actual * hardness.part / hardness.body, attacker );
	payer = combatWallet( attacker );
	if ( isDefined( payer ) )
	{
		if ( payer == attacker )
		{
			attacker.zhunt.damage += actual;
			attacker maps\mp\gametypes\_zhunt_result::recordDamage( self, actual, hitloc );
		}
		if ( self.health > 0 )
		{
			payer maps\mp\gametypes\_zhunt_damage::creditHit( self, weapon, hardness.body );
			if ( payer == attacker && self.zhunt_parts.size == 0 )
				attacker maps\mp\gametypes\_zhunt_combat_hud::showHit( self );
		}
		attacker maps\mp\gametypes\_zhunt_weapons::onDamage( self, actual, weapon, means, hitloc, point, shotDamage, dir );
	}
}

partDamage( hitloc, amount, attacker )
{
	if ( self.zhunt_parts.size == 0 )
		return;
	col = maps\mp\gametypes\_zhunt_damage::hitLocationColumn( hitloc );
	if ( col == 0 )
		return;
	values = strTok( tableLookup( "mp/zhunt_zombie_bodypart_hardness.csv", 0, self.zhunt_classname, col ), "|" );
	if ( values.size < 4 )
		return;
	index = int( values[1] ) - 1;
	if ( index < 0 || index >= self.zhunt_parts.size || self.zhunt_parts[index].broken )
		return;
	part = self.zhunt_parts[index];
	part.damage += amount;
	// Group, threshold and payout are original values. Binding the fraction
	// to max HP and the hardness pair to body/part damage is reconstruction.
	if ( part.damage < self.zhunt_maxhp * float( values[2] ) )
		return;
	part.broken = true;
	maps\mp\gametypes\_zhunt_result::recordPart( self, index + 1 );
	maps\mp\gametypes\_zhunt_reward::partBroken( self, index + 1 );
	payer = combatWallet( attacker );
	if ( isDefined( payer ) )
		payer maps\mp\gametypes\_zhunt_player::credit( int( values[3] ), "boss_part" );
	self maps\mp\gametypes\_zhunt_parts::broken( index, attacker, int( values[3] ) );
	self notify( "zhunt_part_broken", index );
	level notify( "zhunt_boss_part", self.zhunt_kind, index );
}

killed( inflictor, attacker, amount, means, weapon, dir, hitloc, offset )
{
	if ( isDefined( self.zhunt_counted ) )
		return;
	self.zhunt_counted = true;
	maps\mp\gametypes\_zhunt_hud::unmarkBoss( self );
	if ( self.zhunt_parts.size == 0 )
		maps\mp\gametypes\_zhunt_combat_hud::clearDeadTarget( self );
	if ( isDefined( self.zhunt_wound_tags ) )
		self maps\mp\gametypes\_zhunt_parts::woundEffects( false );
	if ( self.zhunt_chapter_combat )
		self thread maps\mp\gametypes\_zhunt_ch1_elites::onDeath();
	maps\mp\gametypes\_zhunt_reward::actorKilled( self );
	payer = combatWallet( attacker );
	if ( isDefined( payer ) )
		attacker maps\mp\gametypes\_zhunt_weapons::onKill( self, weapon, means, hitloc );
	if ( self.zhunt_parts.size > 0 )
	{
		maps\mp\gametypes\_zhunt_hud::setBoss( self.zhunt_id, 0, self.zhunt_maxhp, self.zhunt_parts );
		level notify( "zhunt_boss_killed", self.zhunt_kind );
		// The original mission reward is committed once by chapter completion.
	}
	else if ( isDefined( payer ) )
	{
		column = 7;
		style = 8;
		if ( maps\mp\gametypes\_zhunt_weapons::isHeadshot( means, hitloc ) )
		{
			column = 8;
			style = 9;
		}
		reward = int( tableLookup( "mp/zhunt_zombie_stats.csv", 0, self.zhunt_id, column ) );
		payer maps\mp\gametypes\_zhunt_player::creditBounty( self, reward, "enemy_kill", style );
		attacker.kills = int( attacker.kills ) + 1;
	}
}

pose( clip )
{
	if ( isDefined( self.zhunt_anim ) )
		self clearAnim( self.zhunt_anim, 0.1 );
	self.zhunt_anim = clip;
	self setAnimKnob( clip, 1, 0.1, 1 );
	self setAnimTime( clip, 0 );
}

play( clip )
{
	self pose( clip );
	wait( max( 0.05, getAnimLength( clip ) ) );
}

skill( name, column )
{
	for ( row = 0; row < 128; row++ )
	{
		kind = tableLookupByRow( "mp/zhunt_boss_skills.csv", row, 0 );
		if ( kind == "" )
			break;
		if ( kind == self.zhunt_kind && tableLookupByRow( "mp/zhunt_boss_skills.csv", row, 1 ) == name )
			return tableLookupByRow( "mp/zhunt_boss_skills.csv", row, column );
	}
	return "";
}

pendingSkill()
{
	table = "mp/zhunt_skill_sequence_" + self.zhunt_kind + ".csv";
	percent = self.health * 100.0 / self.zhunt_maxhp;
	group = "";
	for ( row = 0; row < 128; row++ )
	{
		key = tableLookupByRow( table, row, 0 );
		if ( key == "" )
			break;
		if ( percent <= float( tableLookupByRow( table, row, 1 ) ) )
			group = key;
	}
	if ( !isDefined( self.zhunt_sequence_group ) || self.zhunt_sequence_group != group )
	{
		self.zhunt_sequence_group = group;
		self.zhunt_sequence = [];
		self.zhunt_sequence_repeat = [];
		self.zhunt_sequence_index = 0;
		for ( row = 0; row < 128; row++ )
		{
			key = tableLookupByRow( table, row, 0 );
			if ( key == "" )
				break;
			if ( key != group )
				continue;
			skills = strTok( tableLookupByRow( table, row, 5 ), "|" );
			// VM foreach visits the newest array keys first. CSV chains are left to right.
			for ( slot = 0; slot < skills.size; slot++ )
			{
				entry = spawnStruct();
				entry.skill = skills[slot];
				entry.original_row = row;
				entry.original_weight = tableLookupByRow( table, row, 4 );
				self.zhunt_sequence[self.zhunt_sequence.size] = entry;
				if ( tableLookupByRow( table, row, 6 ) != "1" )
					self.zhunt_sequence_repeat[self.zhunt_sequence_repeat.size] = entry;
			}
		}
	}
	if ( self.zhunt_sequence.size == 0 )
		return "";
	return self.zhunt_sequence[self.zhunt_sequence_index].skill;
}

advanceSkill()
{
	self.zhunt_sequence_index++;
	if ( self.zhunt_sequence_index >= self.zhunt_sequence.size )
	{
		if ( self.zhunt_sequence_repeat.size > 0 )
			self.zhunt_sequence = self.zhunt_sequence_repeat;
		self.zhunt_sequence_index = 0;
	}
}

groundAttack( origin, radius, amount, effect, delay )
{
	level endon( "zhunt_stage_finished" );
	wait( delay );
	if ( level.gameEnded || level.zhunt_travelling || !isDefined( self ) || self.health <= 0 )
		return;
	playFx( effect, origin );
	foreach ( player in common_scripts\_pve_companion::combatants() )
		if ( isDefined( player ) && isAlive( player ) && player.sessionstate == "playing" && distanceSquared( origin, player.origin ) <= radius * radius )
			player doDamage( amount, origin, self, self, 0, "MOD_EXPLOSIVE", 0, "none" );
}

strike( radius, damage )
{
	foreach ( player in common_scripts\_pve_companion::combatants() )
		if ( isDefined( player ) && !level.zhunt_stage_finished && isAlive( player ) && player.sessionstate == "playing" && distanceSquared( self.origin, player.origin ) <= radius * radius )
			player doDamage( damage, player.origin, self, self, 0, "MOD_MELEE", 0, "none" );
}

skillStrike( name, origin )
{
	if ( !isDefined( origin ) )
		origin = self.origin;
	shape = self skill( name, 11 );
	dimensions = strTok( self skill( name, 12 ), "|" );
	amount = int( self skill( name, 13 ) );
	if ( dimensions.size < 2 || amount <= 0 )
		return;
	foreach ( player in common_scripts\_pve_companion::combatants() )
	{
		if ( !isDefined( player ) || level.zhunt_stage_finished || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( !insideSkillShape( shape, dimensions, origin, self.angles[1], player.origin ) )
			continue;
		if ( !bulletTracePassed( origin + ( 0, 0, 50 ), player.origin + ( 0, 0, 30 ), false, self ) )
			continue;
		player doDamage( amount, player.origin, self, self, 0, "MOD_MELEE", 0, "none" );
	}
}

// Shapes and dimension strings are original data. Their interpretation here
// (radius/height/arc, or forward/side/height extents) is reconstruction until
// the retail shape consumer is recovered; never substitute a spherical hit.
insideSkillShape( shape, dimensions, origin, yaw, point )
{
	delta = point - origin;
	flat = ( delta[0], delta[1], 0 );
	forward = anglesToForward( ( 0, yaw, 0 ) );
	if ( shape == "rollingBox" && dimensions.size >= 3 )
	{
		right = anglesToRight( ( 0, yaw, 0 ) );
		return abs( vectorDot( flat, forward ) ) <= float( dimensions[0] ) &&
			abs( vectorDot( flat, right ) ) <= float( dimensions[1] ) &&
			abs( delta[2] ) <= float( dimensions[2] );
	}
	if ( abs( delta[2] ) > float( dimensions[1] ) ||
		lengthSquared( flat ) > float( dimensions[0] ) * float( dimensions[0] ) )
		return false;
	if ( shape == "circularSector" && dimensions.size >= 3 )
		return vectorDot( flat, forward ) >= cos( float( dimensions[2] ) * 0.5 ) * length( flat );
	return shape == "cylinder";
}

combat()
{
	if ( self.zhunt_chapter_combat )
	{
		self chapterCombatLoop( self.zhunt_idle, "face enemy" );
		return;
	}
	self endon( "killanimscript" );
	self endon( "death" );
	self animmode( "normal" );
	self orientmode( "face enemy" );
	for ( ;; )
	{
		if ( isDefined( self.zhunt_boss_attack ) )
		{
			self [[self.zhunt_boss_attack]]();
			wait( 0.1 );
			continue;
		}
		self pose( self.zhunt_melee );
		wait( max( 0.1, getAnimLength( self.zhunt_melee ) * 0.45 ) );
		self strike( self.meleeattackdist + 20, self.zhunt_attack_damage );
		wait( max( 0.1, getAnimLength( self.zhunt_melee ) * 0.55 ) );
	}
}

stop()
{
	if ( self.zhunt_chapter_combat )
	{
		self chapterCombatLoop( self.zhunt_idle, "face enemy" );
		return;
	}
	self endon( "killanimscript" );
	self animmode( "normal" );
	self.safeToChangeScript = true;
	self pose( self.zhunt_idle );
	for ( ;; )
		wait( 0.1 );
}

move()
{
	if ( self.zhunt_chapter_combat )
	{
		self chapterCombatLoop( self.zhunt_run, "face motion" );
		return;
	}
	self endon( "killanimscript" );
	self animmode( "normal" );
	self orientmode( "face motion" );
	self.safeToChangeScript = true;
	self pose( self.zhunt_run );
	for ( ;; )
	{
		if ( isDefined( self.zhunt_boss_attack ) )
		{
			attacked = self [[self.zhunt_boss_attack]]();
			if ( attacked )
				self pose( self.zhunt_run );
		}
		wait( 0.1 );
	}
}

// A single native animscript owns the current attack. The pursuit thread
// supplies a goal only; changing state or dying cancels an unspent strike.
chapterCombatLoop( locomotion, facing )
{
	self endon( "killanimscript" );
	self endon( "death" );
	level endon( "zhunt_stage_finished" );
	self.safeToChangeScript = true;
	self animmode( "normal" );
	self orientmode( facing );
	moving = facing == "face motion";
	self pose( locomotion );
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished && self.health > 0 )
	{
		acted = false;
		victim = self target();
		if ( isDefined( self.zhunt_boss_attack ) )
			acted = self [[self.zhunt_boss_attack]]();
		else if ( isDefined( victim ) )
		{
			acted = self maps\mp\gametypes\_zhunt_ch1_elites::combat( victim );
			if ( !acted && ( !isDefined( self.zhunt_elite ) || self.zhunt_elite != "runner" ) )
				acted = self maps\mp\gametypes\_zhunt_ch1_melee::combat( victim );
		}
		if ( moving )
			locomotion = self.zhunt_run;
		if ( acted && self.health > 0 )
		{
			self.safeToChangeScript = true;
			self animmode( "normal" );
			self orientmode( facing );
		}
		if ( isDefined( self.zhunt_ch1_melee ) && self.zhunt_ch1_melee && self.health > 0 )
			self maps\mp\gametypes\_zhunt_ch1_melee::locomotion( moving, victim );
		else if ( self.health > 0 && self.zhunt_anim != locomotion )
			self pose( locomotion );
		wait( 0.1 );
	}
}

death()
{
	self endon( "killanimscript" );
	if ( isDefined( self.zhunt_elite_burst ) )
	{
		self hide();
		wait( 0.05 );
		self delete();
		return;
	}
	self pose( self.zhunt_death );
	wait( max( 3, getAnimLength( self.zhunt_death ) ) );
}
