// Missile Drone (catalogue "missile_drone", 3.19 id 26; activation weapon killstreak_missile_drone,
// projectile missile_drone_projectile_mp).
//
// Adapted from Black Ops II maps\mp\killstreaks\_missile_drone.gsc and the projectile helpers of
// _missile_swarm.gsc (Treyarch / Activision), as dumped in COD-GSC-Source (BO2-GSC). The Hunter-Killer is thrown
// like a grenade; the script replaces the grenade with a homing projectile that climbs to a fixed height, looks for
// an enemy in widening cones and attacks the best target. Changes from the reference, all because this server has
// no counterpart of the BO2 facility:
//   - no client fields (the "target in view" crosshair state and the drone launch animation are client side),
//   - no _killstreakrules: one drone per owner and level.missileDroneMax drones in the air at once,
//   - targets are what this server tracks: players, level.chopper, level.harriers, level.turrets (sentries and
//     SAM turrets), RC-XDs (targetname "rcbomb") and level.dogs, where BO2 used target_getarray,
//   - Missile_SetTargetEnt before anything that needs the lock (this VM's Missile_SetFlightmode requires it).

#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	level.missileDroneFlyHeight = 2400;
	if ( getDvar( "scr_missile_drone_flyheight" ) != "" )
		level.missileDroneFlyHeight = getDvarInt( "scr_missile_drone_flyheight" );
	level.missileDroneMax = 3;
	level.missileDroneLife = 45;
	level.missileDrones = [];

	precacheItem( "missile_drone_projectile_mp" );

	// The drone is a homing projectile. A server build that does not steer guided missiles would fly it straight, so
	// without codol_missileSteering the reward stays unimplemented (kept, not consumed) as it was.
	if ( getDvar( "codol_missileSteering" ) != "1" )
	{
		codolPrintLn( "CoDOL missile drone: this server build does not steer guided missiles; the reward is not registered" );
		return;
	}

	level.killstreakFuncs[ "missile_drone" ] = ::useMissileDrone;
}


// The reward's use function. Like the care-package markers it returns when the weapon was thrown (true) or put
// away before that (false); the dispatcher then consumes or keeps the reward.
useMissileDrone( lifeId )
{
	level.missileDrones = codolDroneCompact( level.missileDrones );

	if ( level.missileDrones.size >= level.missileDroneMax )
	{
		self iPrintLnBold( "Airspace is busy, try again later" );
		return false;
	}

	foreach ( drone in level.missileDrones )
	{
		if ( isDefined( drone.owner ) && drone.owner == self )
		{
			self iPrintLnBold( "Your Missile Drone is still in the air" );
			return false;
		}
	}

	while ( isAlive( self ) && self isChangingWeapon() )
		wait ( 0.05 );

	if ( !isAlive( self ) || level.gameEnded )
		return false;

	throwState = spawnStruct();
	self thread droneThrowWatcher( throwState );

	result = self waittill_any_return( "drone_thrown", "weapon_change", "death", "disconnect", "joined_team", "joined_spectators" );
	if ( result == "weapon_change" )
		waittillframeend;
	self notify( "drone_throw_watch_done" );

	if ( !isDefined( throwState.grenade ) )
		return false;

	self thread launchDrone( lifeId, throwState.grenade, throwState.origin );
	return true;
}


droneThrowWatcher( throwState )
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "drone_throw_watch_done" );

	for ( ;; )
	{
		self waittill( "grenade_fire", grenade, weaponName );

		if ( !isDefined( weaponName ) || !isSubStr( weaponName, "missile_drone" ) )
			continue;

		throwState.grenade = grenade;
		throwState.origin = grenade.origin;
		self notify( "drone_thrown" );
		return;
	}
}


codolDroneCompact( list )
{
	out = [];
	foreach ( item in list )
		if ( isDefined( item ) )
			out[out.size] = item;
	return out;
}


launchDrone( lifeId, grenade, origin )
{
	team = self.team;
	forward = anglesToForward( self getPlayerAngles() );

	// BO2 moves the thrown grenade away and deletes it a frame later; there is nothing left of it to show.
	if ( isDefined( grenade ) )
		grenade delete();

	target = origin + forward * 10000;

	goal = spawn( "script_model", target );
	goal setModel( "tag_origin" );

	drone = magicBullet( "missile_drone_projectile_mp", origin, target, self );
	if ( !isDefined( drone ) )
	{
		goal delete();
		return;
	}

	drone.owner = self;
	drone.team = team;
	drone.lifeId = lifeId;
	drone.goal = goal;
	drone.targetname = "remote_drone";
	drone Missile_SetTargetEnt( goal );

	level.missileDrones[level.missileDrones.size] = drone;
	codolPrintLn( "CoDOL missile drone: " + self.name + " launched, " + level.missileDrones.size + " in the air" );

	self.missileDroneActive = true;
	drone thread droneCleanup( self );
	drone thread droneAbortThink();
	drone thread droneAbortOnGameEnd();
	drone thread droneLifeLimit();
	drone thread droneDamageWatcher();
	drone thread droneTargetSearch();
	drone playSound( "wpn_hunter_ignite" );
}


droneCleanup( owner )
{
	born = getTime();
	if ( getDvarInt( "scr_missile_drone_debug" ) )
		self thread droneTrace();
	self.lastOrigin = self.origin;
	self waittill( "death" );
	if ( getDvarInt( "scr_missile_drone_debug" ) )
		codolPrintLn( "CoDOL missile drone: ended after " + ( getTime() - born ) + " ms near " + self.lastOrigin );
	if ( isDefined( self.goal ) )
		self.goal delete();
	if ( isDefined( owner ) )
		owner.missileDroneActive = undefined;
	level.missileDrones = codolDroneCompact( level.missileDrones );
}


droneTrace()
{
	self endon( "death" );
	for ( ;; )
	{
		self.lastOrigin = self.origin;
		tdist = -1;
		if ( isDefined( self.swarm_target ) )
			tdist = distance( self.origin, self.swarm_target.origin );
		codolPrintLn( "CoDOL missile drone: at " + self.origin + " goal " + self.goal.origin + " target distance " + tdist );
		wait 0.1;
	}
}


// BO2 projectile_abort_think: the drone goes with its owner.
droneAbortThink()
{
	self endon( "death" );
	self.owner waittill_any( "disconnect", "joined_team", "joined_spectators" );
	self detonate();
}

droneAbortOnGameEnd()
{
	self endon( "death" );
	level waittill( "game_ended" );
	self detonate();
}


// A drone that never found anything and never hit anything must not stay forever.
droneLifeLimit()
{
	self endon( "death" );
	wait level.missileDroneLife;
	self detonate();
}


// BO2 watchdamage: any hit by an enemy destroys the drone.
droneDamageWatcher()
{
	self endon( "death" );
	self setCanDamage( true );
	self.maxhealth = 100000;
	self.health = self.maxhealth;

	for ( ;; )
	{
		self waittill( "damage", damage, attacker, direction, point, type );

		if ( !isDefined( attacker ) || !isPlayer( attacker ) )
			continue;
		if ( level.teamBased && isDefined( attacker.team ) && attacker.team == self.team && attacker != self.owner )
			continue;
		if ( attacker == self.owner )
			continue;

		attacker maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "" );
		attacker thread maps\mp\gametypes\_rank::giveRankXP( "kill", 100 );
		attacker notify( "destroyed_killstreak" );
		self detonate();
	}
}


droneTargetSearch()
{
	self endon( "death" );

	searchCos = [];
	searchCos[0] = 0.9;
	searchCos[1] = 0.7071;
	searchCos[2] = 0.5;
	searchCos[3] = 0;

	wait 0.1;
	searchCounter = 0;
	center = level.mapCenter;
	if ( !isDefined( center ) )
		center = self.origin;
	flyZ = center[2] + level.missileDroneFlyHeight;
	// The map's own aircraft height keeps the drone under the sky brush; BO2's fixed 2400 over the centre does not.
	heightEnt = getEnt( "airstrikeheight", "targetname" );
	if ( !isDefined( heightEnt ) )
		heightEnt = getEnt( "air_support_height", "targetname" );
	if ( isDefined( heightEnt ) && heightEnt.origin[2] - 150 < flyZ )
		flyZ = heightEnt.origin[2] - 150;

	for ( ;; )
	{
		target = self droneFindTarget( self.owner, searchCos[searchCounter] );

		if ( searchCounter < searchCos.size - 1 )
		{
			searchCounter++;
		}
		else
		{
			// Nothing in any cone: cruise at the drone height. BO2 steers at a point around the map's centre. This
			// server's missile steering (MissileTrajectory, sidewinder) turns only toward a goal AHEAD of the missile's
			// horizontal heading and brakes when the goal is behind it, so a goal behind the drone stalled it in the air
			// (and a drone climbing straight up has no horizontal heading at all). The goal is therefore always
			// ahead, at most 50 degrees off the heading, turned toward the map's centre.
			yaw = self.angles[1];
			toCenter = vectorToAngles( ( center[0] - self.origin[0], center[1] - self.origin[1], 0 ) );
			turn = droneAngleDelta( yaw, toCenter[1] );
			if ( turn > 50 )
				turn = 50;
			if ( turn < -50 )
				turn = -50;
			goalDir = anglesToForward( ( 0, yaw + turn, 0 ) ) * 1500;
			// Climb gradually (the goal at most 700 above the drone, about a 25 degree slope toward a goal 1500 ahead):
			// a steep climb used up the drone's horizontal speed, and with none left it has no heading to steer by.
			goalZ = self.origin[2] + 700;
			if ( goalZ > flyZ || self.origin[2] > flyZ )
				goalZ = flyZ;
			self.goal.origin = ( self.origin[0] + goalDir[0], self.origin[1] + goalDir[1], goalZ );
			self Missile_SetTargetEnt( self.goal );
		}

		if ( isDefined( target ) )
		{
			// Blocks until the target dies, leaves or is lost, as in BO2.
			self droneAttack( target );
			self Missile_SetTargetEnt( self.goal );
		}

		wait 0.25;
	}
}


droneAttack( target )
{
	self notify( "drone_attack_done" );
	self endon( "target_lost" );

	entity = target["entity"];
	if ( getDvarInt( "scr_missile_drone_debug" ) )
	{
		// IW GSC has no ?: operator (it is a compile error that stops the server).
		label = entity.classname;
		if ( isPlayer( entity ) )
			label = entity.name;
		codolPrintLn( "CoDOL missile drone: attacking " + label + " at " + entity.origin );
	}
	self thread droneCheckTargetLost( target );
	self.swarm_target = entity;

	offset = target["offset"];
	if ( isDefined( offset ) )
		self Missile_SetTargetEnt( entity, offset );
	else
		self Missile_SetTargetEnt( entity );

	self playSound( "veh_harpy_drone_swarm_incomming" );
	// Lets a helicopter or plane that reacts to incoming missiles do so.
	entity notify( "stinger_fired_at_me", self, "missile_drone", self.owner );

	// Watch the target instead of waiting for its death notification: one that died between the choice and this
	// point never notifies again, and the drone then kept homing on the corpse and blew up where the player had died.
	for ( ;; )
	{
		wait 0.1;
		if ( !isDefined( entity ) )
			break;
		if ( isPlayer( entity ) )
		{
			if ( !isAlive( entity ) || entity.sessionstate != "playing" )
				break;
			if ( level.teamBased && entity.team == self.team )
				break;
		}
		else if ( isDefined( entity.health ) && entity.health <= 0 )
		{
			break;
		}
	}

	self.swarm_target = undefined;
	self notify( "drone_attack_done" );
}


// Three failed line-of-sight checks in a row, a quarter second apart, lose the target.
droneCheckTargetLost( target )
{
	self endon( "death" );
	self endon( "target_lost" );
	self endon( "drone_attack_done" );
	entity = target["entity"];
	if ( !isDefined( entity ) )
	{
		self notify( "target_lost" );
		return;
	}
	entity endon( "death" );
	entity endon( "disconnect" );
	entity endon( "joined_team" );
	entity endon( "joined_spectators" );

	failures = 0;
	for ( ;; )
	{
		if ( !isDefined( entity ) )
		{
			self notify( "target_lost" );
			return;
		}

		offset = ( 0, 0, 0 );
		if ( isDefined( target["offset"] ) )
			offset = target["offset"];

		if ( bulletTracePassed( self.origin, entity.origin + offset, false, entity ) )
		{
			failures = 0;
		}
		else
		{
			failures++;
			if ( failures >= 3 )
			{
				self notify( "target_lost" );
				return;
			}
		}
		wait 0.25;
	}
}


droneFindTarget( owner, minCos )
{
	ks = self droneFindKillstreakTarget( owner, minCos );
	player = self droneFindPlayerTarget( owner, minCos );

	if ( isDefined( ks ) && !isDefined( player ) )
		return ks;
	if ( !isDefined( ks ) && isDefined( player ) )
		return player;
	if ( isDefined( ks ) && isDefined( player ) )
	{
		if ( player["dotprod"] < ks["dotprod"] )
			return ks;
		return player;
	}
	return undefined;
}


droneKillstreakCandidates()
{
	list = [];

	if ( isDefined( level.chopper ) )
		list[list.size] = level.chopper;

	if ( isDefined( level.harriers ) )
		foreach ( harrier in level.harriers )
			if ( isDefined( harrier ) )
				list[list.size] = harrier;

	if ( isDefined( level.turrets ) )
		foreach ( turret in level.turrets )
			if ( isDefined( turret ) )
				list[list.size] = turret;

	foreach ( rc in getEntArray( "rcbomb", "targetname" ) )
		if ( isDefined( rc ) )
			list[list.size] = rc;

	if ( isDefined( level.dogs ) )
		foreach ( dog in level.dogs )
			if ( isDefined( dog ) )
				list[list.size] = dog;

	return list;
}


droneFindKillstreakTarget( owner, minCos )
{
	candidates = droneKillstreakCandidates();
	if ( candidates.size <= 0 )
		return undefined;

	candidates = self droneSortByDot( candidates, minCos );

	foreach ( candidate in candidates )
	{
		if ( isDefined( candidate.owner ) && candidate.owner == owner )
			continue;
		if ( isDefined( candidate.script_owner ) && candidate.script_owner == owner )
			continue;
		if ( level.teamBased && isDefined( candidate.team ) && candidate.team == self.team )
			continue;
		if ( level.teamBased && isDefined( candidate.aiteam ) && candidate.aiteam == self.team )
			continue;
		if ( isDefined( candidate.vehicletype ) && candidate.vehicletype == "heli_supplydrop_mp" )
			continue;
		if ( isDefined( candidate.health ) && candidate.health <= 0 )
			continue;
		if ( isDefined( candidate.codolSamIgnored ) && candidate.codolSamIgnored )
			continue;

		if ( bulletTracePassed( self.origin, candidate.origin, false, candidate ) )
		{
			ks = [];
			ks["entity"] = candidate;
			ks["offset"] = ( 0, 0, -10 );
			if ( isDefined( candidate.sortedDot ) )
				ks["dotprod"] = candidate.sortedDot;
			else
				ks["dotprod"] = -1;
			return ks;
		}
	}
	return undefined;
}


droneValidPlayer( player, owner )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return false;
	if ( player.sessionstate != "playing" )
		return false;
	if ( isDefined( owner ) && player == owner )
		return false;
	if ( level.teamBased && player.team == self.team )
		return false;
	if ( player _hasPerk( "specialty_coldblooded" ) || player _hasPerk( "specialty_nottargetedbyairsupport" ) )
		return false;
	if ( isDefined( player.spawnTime ) && getTime() - player.spawnTime < 3000 )
		return false;
	return true;
}


droneFindPlayerTarget( owner, minCos )
{
	players = self droneSortByDot( level.players, minCos );

	bestRating = -1;
	best = undefined;

	foreach ( player in players )
	{
		if ( !droneValidPlayer( player, owner ) )
			continue;

		offset = undefined;
		rating = 0;
		viewHeight = player getPlayerViewHeight();
		head = ( 0, 0, viewHeight );

		if ( bulletTracePassed( self.origin, player.origin, false, player ) )
		{
			offset = ( 0, 0, 0 );
			rating += 4;
		}
		if ( bulletTracePassed( self.origin, player.origin + head, false, player ) )
		{
			if ( !isDefined( offset ) )
				offset = head;
			rating += 3;
		}
		if ( bulletTracePassed( player.origin + head, player.origin + head + ( 0, 0, 96 ), false, player ) )
		{
			if ( !isDefined( offset ) )
				offset = ( 0, 0, 30 );
			rating += 2;
		}

		if ( rating > bestRating )
		{
			bestRating = rating;
			best = [];
			best["entity"] = player;
			best["offset"] = offset;
			if ( isDefined( player.sortedDot ) )
				best["dotprod"] = player.sortedDot;
			else
				best["dotprod"] = -1;

			if ( bestRating >= 9 )
				return best;
		}
	}

	if ( bestRating >= 3 )
		return best;
	return undefined;
}


// BO2 get_array_sorted_dot_prod: the entities within minCos of the drone's heading, best aligned first.
droneSortByDot( list, minCos )
{
	// The cone is measured on the horizontal heading: the drone climbs steeply, and against a heading pointing
	// up no player on the ground is ever "ahead".
	forward = anglesToForward( ( 0, self.angles[1], 0 ) );
	kept = [];
	cosines = [];

	foreach ( ent in list )
	{
		if ( !isDefined( ent ) )
			continue;
		flat = ( ent.origin[0] - self.origin[0], ent.origin[1] - self.origin[1], 0 );
		cosine = 1;
		if ( lengthSquared( flat ) > 1 )
			cosine = vectorDot( forward, vectorNormalize( flat ) );
		if ( isDefined( minCos ) && cosine < minCos )
			continue;
		ent.sortedDot = cosine;
		kept[kept.size] = ent;
		cosines[cosines.size] = cosine;
	}

	for ( i = 0; i < kept.size; i++ )
	{
		best = i;
		for ( j = i + 1; j < kept.size; j++ )
			if ( cosines[j] > cosines[best] )
				best = j;
		if ( best != i )
		{
			tmpEnt = kept[i];
			kept[i] = kept[best];
			kept[best] = tmpEnt;
			tmpCos = cosines[i];
			cosines[i] = cosines[best];
			cosines[best] = tmpCos;
		}
	}
	return kept;
}


// The signed turn, in degrees, from yaw a to yaw b (-180..180).
droneAngleDelta( a, b )
{
	d = b - a;
	while ( d > 180 )
		d -= 360;
	while ( d < -180 )
		d += 360;
	return d;
}
