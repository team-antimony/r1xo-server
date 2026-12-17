#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;
#include common_scripts\utility;

init()
{
	maps\mp\killstreaks\_sr71::init();
	precacheString( &"MP_WAR_RADAR_ACQUIRED" );
	precacheString( &"MP_WAR_RADAR_ACQUIRED_ENEMY" );
	precacheString( &"MP_WAR_RADAR_EXPIRED" );
	precacheString( &"MP_WAR_RADAR_EXPIRED_ENEMY" );
	
	precacheString( &"MP_WAR_COUNTER_RADAR_ACQUIRED" );	
	precacheString( &"MP_WAR_COUNTER_RADAR_ACQUIRED_ENEMY" );
	precacheString( &"MP_WAR_COUNTER_RADAR_EXPIRED" );
	precacheString( &"MP_WAR_COUNTER_RADAR_EXPIRED_ENEMY" );
	
	precacheModel( "vehicle_uav_static02_mp" );
	precacheModel( "vehicle_counter_uav_static02_mp" );
	
	level.radarViewTime = 30; // time radar remains active
	level.uavBlockTime = 30; // this only seems to be used for the FFA version.
	
	assert( level.radarViewTime > 7 );
	assert( level.uavBlockTime > 7 );

	level.uav_fx[ "explode" ] = loadFx( "explosions/helicopter_explosion_cobra_low" );

	level.killStreakFuncs["uav"] = ::tryUseUAV;
	level.killStreakFuncs["double_uav"] = ::tryUseDoubleUAV;
	level.killStreakFuncs["counter_uav"] = ::tryUseCounterUAV;
	
	minimapOrigins = getEntArray( "minimap_corner", "targetname" );
	if ( miniMapOrigins.size >= 2 )
		uavOrigin = maps\mp\gametypes\_spawnlogic::findBoxCenter( miniMapOrigins[0].origin, miniMapOrigins[1].origin );
	else
		uavOrigin = (0,0,0);
	
	level.UAVRig = spawn( "script_model", uavOrigin );
	level.UAVRig setModel( "c130_zoomrig" );
	level.UAVRig.angles = (0,115,0);
	level.UAVRig hide();

	level.UAVRig thread rotateUAVRig();
	
	if ( level.teamBased )
	{
		level.radarMode["allies"] = "normal_radar";
		level.radarMode["axis"] = "normal_radar";
		level.activeUAVs["allies"] = 0;
		level.activeUAVs["axis"] = 0;
		level.activeCounterUAVs["allies"] = 0;
		level.activeCounterUAVs["axis"] = 0;
	
		level.uavModels["allies"] = [];
		level.uavModels["axis"] = [];
	}
	else
	{	
		level.radarMode = [];
		level.activeUAVs = [];
		level.activeCounterUAVs = [];
		
		level.uavModels = [];
		
		level thread onPlayerConnect();		
		level thread onSpawnedPlayersFFA();
	}

	level thread UAVTracker();
	level thread finishUAVsAtGameEnd();
}


onPlayerConnect()
{
	level endon( "game_ended" );

	for(;;)
	{
		level waittill( "connected", player );
		
		level.activeUAVs[ player.guid ] = 0;
		level.activeCounterUAVs[ player.guid ] = 0;
		
		level.radarMode[ player.guid ] = "normal_radar";

		player thread watchPlayerDisconnectFFA( player.guid );
	}
}

watchPlayerDisconnectFFA( guid )
{
	level endon( "game_ended" );
	self waittill( "disconnect" );

	if ( !isDefined( guid ) )
		return;

	level.activeUAVs[ guid ] = 0;
	level.activeCounterUAVs[ guid ] = 0;
	level.radarMode[ guid ] = "normal_radar";
	waitframe();
	level notify( "uav_update" );
}


// Free-for-all only. A respawn's ClientSpawn clears the gclient the script
// owns its per-player radar state in (hasRadar / hasSpyplane / radarMode /
// isRadarBlocked), and updatePlayersUAVStatus() only runs when a "uav_update"
// fires, so a player's own UAV sweep and the counter-UAV jam both vanished on
// death and stayed gone until the next streak started or expired. IW4's
// scripts reapply setEMPJammed on "spawned_player" for the same reason; this
// re-evaluates the whole FFA set, which is idempotent.
onSpawnedPlayersFFA()
{
	level endon( "game_ended" );

	for(;;)
	{
		level waittill( "player_spawned", player );
		updatePlayersUAVStatus();
	}
}

rotateUAVRig()
{
	self endon( "codol_uav_rig_removed" );
	for (;;)
	{
		self rotateyaw( -360, 60 );
		wait ( 60 );
	}
}


launchUAV( owner, team, duration, isCounter )
{
	level endon( "game_ended" );

	zOffset = randomIntRange( 3000, 5000 );

	angle = randomInt( 360 );
	radiusOffset = randomInt( 2000 ) + 5000;

	xOffset = cos( angle ) * radiusOffset;
	yOffset = sin( angle ) * radiusOffset;

	angleVector = vectorNormalize( (xOffset,yOffset,zOffset) );
	angleVector = vector_multiply( angleVector, randomIntRange( 6000, 7000 ) );

	flyInTime = 3.0;
	rigOrigin = level.UAVRig getTagOrigin( "tag_origin" );
	rigYawAtArrival = level.UAVRig.angles[1] - ( 6.0 * flyInTime );
	arrivalX = rigOrigin[0] + angleVector[0] * cos( rigYawAtArrival ) - angleVector[1] * sin( rigYawAtArrival );
	arrivalY = rigOrigin[1] + angleVector[0] * sin( rigYawAtArrival ) + angleVector[1] * cos( rigYawAtArrival );
	arrivalOrigin = ( arrivalX, arrivalY, rigOrigin[2] + angleVector[2] );
	arrivalAngles = ( 0, rigYawAtArrival + angle - 90, 0 );
	startOrigin = arrivalOrigin - vector_multiply( anglesToForward( arrivalAngles ), 15000 );

	UAVModel = spawn( "script_model", startOrigin );
	UAVModel.angles = arrivalAngles;

	if ( isCounter )
		UAVModel setModel( "vehicle_counter_uav_static02_mp" );
	else
		UAVModel setModel( "vehicle_uav_static02_mp" );
		
	UAVModel thread damageTracker( isCounter );
	UAVModel.team = team;
	UAVModel.owner = owner;

	UAVModel thread handleIncomingStinger();

	addUAVModel( UAVModel );

	UAVModel thread updateUAVModelVisibility();	
		
	if ( isCounter )
		UAVModel addActiveCounterUAV();
	else
		UAVModel addActiveUAV();

	level notify ( "uav_update" );

	UAVModel moveTo( arrivalOrigin, flyInTime, 0, flyInTime * 0.5 );
	UAVModel waittill_notify_or_timeout_hostmigration_pause( "death", flyInTime );

	if ( isDefined( UAVModel ) && UAVModel.health > 0 )
	{
		UAVModel linkTo( level.UAVRig, "tag_origin", angleVector, (0,angle - 90,0) );
		orbitTime = duration - 7 - flyInTime;
		if ( orbitTime < 0 )
			orbitTime = 0;
		UAVModel waittill_notify_or_timeout_hostmigration_pause( "death", orbitTime );
	}

	if ( UAVModel.health <= 0 )
	{
		forward = vector_multiply( anglesToRight( UAVModel.angles ), 200 );
		playFx ( level.uav_fx[ "explode" ], UAVModel.origin, forward );
	}
	else
	{
		UAVModel unlink();
	
		destPoint = UAVModel.origin + vector_multiply( anglestoforward( UAVModel.angles ), 20000 );
		UAVModel moveTo( destPoint, 60 );
		// Both C1 static02 aircraft in common_gametype_mp contain tag_origin.
		PlayFXOnTag( level._effect[ "ac130_engineeffect" ] , UAVModel, "tag_origin" );

		UAVModel waittill_notify_or_timeout_hostmigration_pause( "death", 3 );

		if ( isDefined( UAVModel ) && UAVModel.health > 0 )
		{
			UAVModel moveTo( destPoint, 4, 4, 0.0 );

			UAVModel waittill_notify_or_timeout_hostmigration_pause( "death", 4 );
		}

		if ( isDefined( UAVModel ) && UAVModel.health <= 0 )
		{
			forward = vector_multiply( anglesToRight( UAVModel.angles ), 200 );
			playFx ( level.uav_fx[ "explode" ], UAVModel.origin, forward );
		}
	}

	uavTeam = team;
	if ( isDefined( UAVModel ) )
	{
		if ( isCounter )
			UAVModel removeActiveCounterUAV();
		else
			UAVModel removeActiveUAV();

		UAVModel delete();
	}
	removeUAVModel( UAVModel, uavTeam );

	level notify ( "uav_update" );
}


waittill_notify_or_timeout_hostmigration_pause( msg, timer )
{
	self endon( msg );
	
	maps\mp\gametypes\_hostmigration::waitLongDurationWithHostMigrationPause( timer );
}


updateUAVModelVisibility()
{
	self endon ( "death" );

	for ( ;; )
	{
		level waittill_either ( "joined_team", "uav_update" );
		
		self hide();
		foreach ( player in level.players )
		{
			if ( level.teamBased )
			{
				if ( player.team != self.team )
					self showToPlayer( player );
			}
			else
			{
				if ( isDefined( self.owner ) && player == self.owner )
					continue;
					
				self showToPlayer( player );
			}
		}
	}	
}


damageTracker( isCounterUAV )
{
	level endon ( "game_ended" );
	
	self setCanDamage( true );
	self.maxhealth = 700;
	self.health = self.maxhealth;
	owner = self.owner;
	team = self.team;
	
	for ( ;; )
	{
		self waittill ( "damage", damage, attacker, direction_vec, point, sMeansOfDeath );
		
		if ( !isDefined( attacker ) || !isPlayer( attacker ) )
		{
			if ( !isDefined( self ) || self.health <= 0 )
				return;
				
			continue;
		}

		if ( level.teamBased && isDefined( attacker.team ) && attacker.team == team )
		{
			if ( isDefined( self ) )
				self.health += damage;
			continue;
		}
			
		attacker maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "" );

		if ( attacker _hasPerk( "specialty_armorpiercing" ) && isDefined( self ) )
		{
			damageAdd = damage*level.armorPiercingMod;
			self.health -= int(damageAdd);
		}
		
		if ( !isDefined( self ) || self.health <= 0 )
		{
			if ( !isDefined( owner ) || attacker != owner )
			{
				if ( isCounterUAV )
					thread teamPlayerCardSplash( "callout_destroyed_counter_uav", attacker );
				else
					thread teamPlayerCardSplash( "callout_destroyed_uav", attacker );

				thread maps\mp\gametypes\_missions::vehicleKilled( owner, self, undefined, attacker, damage, sMeansOfDeath );
				attacker thread maps\mp\gametypes\_rank::giveRankXP( "kill", 50 );
				attacker notify( "destroyed_killstreak" );
			}
			if ( isDefined( self ) )
				self notify( "death" );
			return;
		}
	}
}


tryUseUAV( lifeId )
{
	return useUAV( "uav" );
}


tryUseDoubleUAV( lifeId )
{
	return useUAV( "double_uav" );
}


tryUseCounterUAV( lifeId )
{
	return useUAV( "counter_uav" );
}


useUAV( uavType )
{
	self maps\mp\_matchdata::logKillstreakEvent( uavType, self.origin );

	team = self.pers["team"];		
	useTime = level.radarViewTime;

	level thread launchUAV( self, team, useTime, uavType == "counter_uav" );

	if ( uavType == "counter_uav" )
		self notify( "used_counter_uav" );
	else
		self notify( "used_uav" );
	
	return true;
}


UAVTracker()
{
	level endon ( "game_ended" );
	
	for ( ;; )
	{
		level waittill ( "uav_update" );
		
		if ( level.teamBased )
		{
			updateTeamUAVStatus( "allies" );
			updateTeamUAVStatus( "axis" );		
		}
		else
		{
			updatePlayersUAVStatus();
		}
	}
}


// FFA radar state is keyed by guid. Without this the entries of a departed
// player stayed in level.activeUAVs/activeCounterUAVs/radarMode for the rest
// of the match (164 native refreshAfterDisconnect recomputes the roster).
onPlayerDisconnect()
{
	for ( ;; )
	{
		level waittill( "disconnected", player );
		if ( !isDefined( player ) || !isDefined( player.guid ) )
			continue;
		level.activeUAVs[ player.guid ] = 0;
		level.activeCounterUAVs[ player.guid ] = 0;
		level.radarMode[ player.guid ] = "normal_radar";
		waitframe();
		level notify( "uav_update" );
	}
}

// 164 native finishAtGameEnd: retire every aircraft and the shared rig with
// the level instead of leaving launch threads to wait on freed entities.
finishUAVsAtGameEnd()
{
	level waittill( "game_ended" );

	if ( isDefined( level.UAVModels ) )
	{
		if ( level.teamBased )
		{
			// Per-team arrays, not a flat list: iterating level.UAVModels itself
			// yields arrays ("array is not an entity", qconsole 2026-12-03).
			if ( isDefined( level.UAVModels["allies"] ) )
			{
				foreach ( model in level.UAVModels["allies"] )
					if ( isDefined( model ) )
						model delete();
				level.UAVModels["allies"] = [];
			}
			if ( isDefined( level.UAVModels["axis"] ) )
			{
				foreach ( model in level.UAVModels["axis"] )
					if ( isDefined( model ) )
						model delete();
				level.UAVModels["axis"] = [];
			}
		}
		else
		{
			foreach ( model in level.UAVModels )
				if ( isDefined( model ) )
					model delete();
			level.UAVModels = [];
		}
	}

	if ( level.teamBased )
	{
		level.activeUAVs["allies"] = 0;
		level.activeUAVs["axis"] = 0;
		level.activeCounterUAVs["allies"] = 0;
		level.activeCounterUAVs["axis"] = 0;
	}
	else
	{
		level.activeUAVs = [];
		level.activeCounterUAVs = [];
	}

	if ( isDefined( level.UAVRig ) )
	{
		level.UAVRig notify( "codol_uav_rig_removed" );
		level.UAVRig delete();
		level.UAVRig = undefined;
	}
}

updateTeamUAVStatus( team )
{
	activeUAVs = level.activeUAVs[team];
	activeCounterUAVs = level.activeCounterUAVs[level.otherTeam[team]];

	if ( !activeCounterUAVs )
		unblockTeamRadar( team );
	else
		blockTeamRadar( team );
		
	if ( !activeUAVs )
	{
		level.radarMode[team] = "normal_radar";
		// 3.19: the client reads the spyplane input slot (set by setTeamSpyplane), not radarMode. EF's _uav.gsc does the same.
		setTeamSpyplane( team, 0 );
		setTeamRadarWrapper( team, 0 );
		return;
	}

	if ( activeUAVs > 1 )
		level.radarMode[team] = "fast_radar";
	else
		level.radarMode[team] = "normal_radar";

	updateTeamUAVType();
	setTeamSpyplane( team, int( min( activeUAVs, 2 ) ) );
	setTeamRadarWrapper( team, 1 );	
}


updatePlayersUAVStatus()
{
	totalActiveCounterUAVs = 0;
	counterUAVPlayer = undefined;
	
	foreach ( player in level.players )
	{
		activeUAVs = level.activeUAVs[ player.guid ];
		activeCounterUAVs = level.activeCounterUAVs[ player.guid ];
		
		if ( activeCounterUAVs )
		{
			totalActiveCounterUAVs++;
			counterUAVPlayer = player;
		}
		
		if ( !activeUAVs )
		{
			player.hasRadar = false;
			player.hasSpyplane = 0;
			player.radarMode = "normal_radar";
			continue;
		}
		
		if ( activeUAVs > 1 )
			player.radarMode = "fast_radar";
		else
			player.radarMode = "normal_radar";
			
		player.hasSpyplane = int( min( activeUAVs, 2 ) );
		player.hasRadar = true;
	}
	
	foreach ( player in level.players )
	{
		if ( !totalActiveCounterUAVs )
		{
			player.isRadarBlocked = false;
			continue;
		}
		
		if ( totalActiveCounterUAVs == 1 && player == counterUAVPlayer )
			player.isRadarBlocked = false;
		else
			player.isRadarBlocked = true;
	}
}


blockPlayerUAV()
{
	self endon ( "disconnect" );
	
	self notify ( "blockPlayerUAV" );
	self endon ( "blockPlayerUAV" );

	self.isRadarBlocked = true;
	
	wait ( level.uavBlockTime );

	self.isRadarBlocked = false;

	//self iPrintLn( &"MP_WAR_COUNTER_RADAR_EXPIRED" );
}


updateTeamUAVType()
{
	foreach ( player in level.players )
	{
		if ( player.team == "spectator" )
			continue;
		
		player.radarMode = level.radarMode[player.team];
	}
}



usePlayerUAV( doubleUAV, useTime )
{
	level endon("game_ended");
	self endon("disconnect");

	self notify ( "usePlayerUAV" );
	self endon ( "usePlayerUAV" );
	
	if ( doubleUAV )
		self.radarMode = "fast_radar";
	else
		self.radarMode = "normal_radar";

	self.hasSpyplane = 1 + int( doubleUAV );
	self.hasRadar = true;

	wait ( useTime );

	self.hasSpyplane = 0;
	self.hasRadar = false;
	
	//self iPrintLn( &"MP_WAR_RADAR_EXPIRED" );
}


setTeamRadarWrapper( team, value )
{
	setTeamRadar( team, value );
	level notify( "radar_status_change", team );
}



handleIncomingStinger()
{
	level endon ( "game_ended" );
	self endon ( "death" );
	
	for ( ;; )
	{
		level waittill ( "stinger_fired", player, missile, lockTarget );
		
		if ( !IsDefined( lockTarget ) || (lockTarget != self) )
			continue;
			
		missile thread stingerProximityDetonate( lockTarget, player );
	}
}


stingerProximityDetonate( targetEnt, player )
{
	self endon ( "death" );

	minDist = distance( self.origin, targetEnt GetPointInBounds( 0, 0, 0 ) );
	lastCenter = targetEnt GetPointInBounds( 0, 0, 0 );

	for ( ;; )
	{
		// UAV already destroyed
		if ( !isDefined( targetEnt ) )
			center = lastCenter;
		else
			center = targetEnt GetPointInBounds( 0, 0, 0 );
			
		lastCenter = center;		
		
		curDist = distance( self.origin, center );
		
		if ( curDist < minDist )
			minDist = curDist;
		
		if ( curDist > minDist )
		{
			if ( curDist > 1536 )
				return;
				
			radiusDamage( self.origin, 1536, 1000, 1000, player );
			playFx( level.stingerFXid, self.origin );

			//self playSound( "remotemissile_explode" );
			self hide();
			
			self notify("deleted");
			wait ( 0.05 );
			self delete();
			if ( isDefined( player ) )
				player notify( "killstreak_destroyed" );
			return;
		}
		
		wait ( 0.05 );
	}	
}


addUAVModel( UAVModel )
{
	if ( level.teamBased )
		level.UAVModels[UAVModel.team][level.UAVModels[UAVModel.team].size] = UAVModel;
	else
		level.UAVModels[UAVModel.owner.guid + "_" + getTime()] = UAVModel;	
}	


removeUAVModel( UAVModel, team )
{
	UAVModels = [];

	if ( level.teamBased )
	{
		if ( !isDefined( team ) && isDefined( UAVModel ) )
			team = UAVModel.team;
		if ( !isDefined( team ) || !isDefined( level.UAVModels[team] ) )
			return;
		
		foreach ( uavModel in level.UAVModels[team] )
		{
			if ( !isDefined( uavModel ) )
				continue;
				
			UAVModels[UAVModels.size] = uavModel;
		}

		level.UAVModels[team] = UAVModels;
	}
	else
	{
		foreach ( uavModel in level.UAVModels )
		{
			if ( !isDefined( uavModel ) )
				continue;
				
			UAVModels[UAVModels.size] = uavModel;
		}

		level.UAVModels = UAVModels;
	}	
}


addActiveUAV()
{
	if ( level.teamBased )
		level.activeUAVs[self.team]++;	
	else
		level.activeUAVs[self.owner.guid]++;
/*
	if ( level.teamBased )
	{
		foreach ( player in level.players )
		{
			if ( player.team == self.team )
				player iPrintLn( &"MP_WAR_RADAR_ACQUIRED", self.owner, level.radarViewTime );
			else if ( player.team == level.otherTeam[self.team] )
				player iPrintLn( &"MP_WAR_RADAR_ACQUIRED_ENEMY", level.radarViewTime  );
		}
	}	
	else
	{
		foreach ( player in level.players )
		{
			if ( player == self.owner )
				player iPrintLn( &"MP_WAR_RADAR_ACQUIRED", self.owner, level.radarViewTime );
			else
				player iPrintLn( &"MP_WAR_RADAR_ACQUIRED_ENEMY", level.radarViewTime );
		}
	}
*/
}


addActiveCounterUAV()
{
	if ( level.teamBased )
		level.activeCounterUAVs[self.team]++;	
	else
		level.activeCounterUAVs[self.owner.guid]++;	
/*
	if ( level.teamBased )
	{
		foreach ( player in level.players )
		{
			if ( player.team == self.team )
				player iPrintLn( &"MP_WAR_COUNTER_RADAR_ACQUIRED", self.owner, level.uavBlockTime );
			else if ( player.team == level.otherTeam[self.team] )
				player iPrintLn( &"MP_WAR_COUNTER_RADAR_ACQUIRED_ENEMY", level.uavBlockTime );
		}
	}	
	else
	{
		foreach ( player in level.players )
		{
			if ( player == self.owner )
				player iPrintLn( &"MP_WAR_COUNTER_RADAR_ACQUIRED", self.owner, level.uavBlockTime );
			else
				player iPrintLn( &"MP_WAR_COUNTER_RADAR_ACQUIRED_ENEMY", level.uavBlockTime );
		}
	}
*/
}


removeActiveUAV()
{
	if ( level.teamBased )
	{
		level.activeUAVs[self.team]--;
		
		if ( !level.activeUAVs[self.team] )
		{
			//printOnTeam( &"MP_WAR_RADAR_EXPIRED", self.team );
			//printOnTeam( &"MP_WAR_RADAR_EXPIRED_ENEMY", level.otherTeam[self.team] );
		}
	}
	else if ( isDefined( self.owner ) )
	{
		level.activeUAVs[self.owner.guid]--;
	}
}


removeActiveCounterUAV()
{
	if ( level.teamBased )
	{
		level.activeCounterUAVs[self.team]--;

		if ( !level.activeCounterUAVs[self.team] )
		{
			//printOnTeam( &"MP_WAR_COUNTER_RADAR_EXPIRED", self.team );
			//printOnTeam( &"MP_WAR_COUNTER_RADAR_EXPIRED_ENEMY", level.otherTeam[self.team] );
		}
	}
	else if ( isDefined( self.owner ) )
	{
		level.activeCounterUAVs[self.owner.guid]--;
	}
}
