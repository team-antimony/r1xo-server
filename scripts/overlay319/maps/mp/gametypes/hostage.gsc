#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Hostage Rescue (engine gametype name "hostage", 3.19 row 18 MPUI_HOSTAGE)

	Objective:  OBJECTIVES_HOSTAGE "rescue the hostages". Attackers find the hostages and defuse the bombs on them
	            (OBJECTIVES_HOSTAGE_HINT_ATTACK, HOSTAGE_INTERACT_DEFUSE: hold Use); a freed hostage follows its
	            rescuer (HOSTAGE_INTERACT_WHISTLE) and is rescued when it reaches the attackers' rescue area.
	            Defenders stop them (OBJECTIVES_HOSTAGE_HINT_DEFEND).
	Rounds:     3.19's scr_hostage_* defaults: 11 rounds of 4 min, first to 6, sides swap after 5 (two halves,
	            HOSTAGE_ATTACK_1ST_HALF / _2ND_HALF "round &&1"). Attackers win a round by rescuing every hostage or
	            wiping out the defenders; defenders win on time or by wiping out the attackers. Each rescued hostage is
	            also a team point. At 5-5 the 11th round is overtime with the one hostage_overtime hostage
	            (HOSTAGE_ATTACK_OVERTIME): first rescue or elimination wins. One life per round. HOSTAGE_MORE_RESCUED_*
	            (a rescue-count tiebreak) is not used.
	Map data:   3.19's own hostage entities: script_origin civ_spawner (the hostages), hostage_overtime, the
	            mp_hostage_spawn_attacker / _defender spawns, and the script_brushmodel of gameobject "hostage" next to
	            the attacker spawns as the rescue area (else the attacker spawns' centre, radius 256). Present on
	            mp_afghan, mp_crash_tropical, mp_cross_fire, mp_estate_tropical, mp_fav_tropical, mp_overgrown,
	            mp_seatown, mp_storm_spring (ents scan of 37 map zones).
	Not ported: the hostages are props, not walking AI (they glide after the rescuer); the defenders' kidnap
	            (HOSTAGE_INTERACT_T) and the champion characters (mp/mpchampion*_hostage.csv) are left out.
	Hostage looks: 3.19 names them (mp/hostage_civilians.csv: Danny, Fuller, StudentA, Judy, StudentB) but their models
	            are in common_gametype_hostage; a player body the client numbers stands in (scr_hostage_model).
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	// 3.19 default_mp_gamesettings.cfg scr_hostage_*: 4 min rounds, 11 rounds, first to 6, sides swap after 5 (the
	// HOSTAGE_ATTACK_1ST_HALF / _2ND_HALF "half - round &&1" texts), 1 life; at 5-5 the 11th round is the overtime
	// round (HOSTAGE_ATTACK_OVERTIME). This replaced a two-round match decided by total rescues.
	registerRoundSwitchDvar( level.gameType, 5, 0, 10 );
	registerTimeLimitDvar( level.gameType, 4, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 500 );
	registerRoundLimitDvar( level.gameType, 11, 0, 21 );
	registerWinLimitDvar( level.gameType, 6, 0, 11 );
	registerNumLivesDvar( level.gameType, 1, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.objectiveBased = true;

	level.hostageModel = getDvar( "scr_hostage_model" );
	if ( level.hostageModel == "" || !codol_isModelMounted( level.hostageModel ) )
	{
		level.hostageModel = "prop_dogtags_friend";
		foreach ( m in strTok( "body_chameleon_tf_m_02 body_chameleon_sc_m_02 body_chameleon_tf_f_02", " " ) )
		{
			if ( codol_isModelMounted( m ) )
			{
				level.hostageModel = m;
				break;
			}
		}
	}
	precacheModel( level.hostageModel );
	precacheString( &"HOSTAGE_INTERACT_DEFUSE" );
	level.hostageDefuseTime = r1m_dvarFloat( "scr_hostage_defuseTime", 4 );

	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onDeadEvent = ::onDeadEvent;
	level.onTimeLimit = ::onTimeLimit;
	level.onOneLeftEvent = ::onOneLeftEvent;

	game["dialog"]["gametype"] = "searchdestroy";
}

onStartGameType()
{
	setClientNameMode( "manual_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;
	if ( !isDefined( game["hostageRescued"] ) )
	{
		game["hostageRescued"]["allies"] = 0;
		game["hostageRescued"]["axis"] = 0;
	}
	if ( !isDefined( game["originalAttackers"] ) )
		game["originalAttackers"] = "allies";
	game["attackers"] = game["originalAttackers"];
	game["defenders"] = getOtherTeam( game["attackers"] );
	if ( game["switchedsides"] )
	{
		game["attackers"] = getOtherTeam( game["originalAttackers"] );
		game["defenders"] = game["originalAttackers"];
	}

	setObjectiveText( game["attackers"], &"OBJECTIVES_HOSTAGE" );
	setObjectiveText( game["defenders"], &"OBJECTIVES_HOSTAGE" );
	setObjectiveScoreText( game["attackers"], &"OBJECTIVES_HOSTAGE_SHORT" );
	setObjectiveScoreText( game["defenders"], &"OBJECTIVES_HOSTAGE_SHORT" );
	setObjectiveHintText( game["attackers"], &"OBJECTIVES_HOSTAGE_HINT_ATTACK" );
	setObjectiveHintText( game["defenders"], &"OBJECTIVES_HOSTAGE_HINT_DEFEND" );

	level thread r1m_endReport();
	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	// getEntArray, not getSpawnpointArray: the latter falls back to made-up points (r1_spawnFallback) on maps without them
	level.hostageOwnSpawns = getEntArray( "mp_hostage_spawn_attacker", "classname" ).size > 0;
	if ( level.hostageOwnSpawns )
	{
		maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_hostage_spawn_attacker" );
		maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_hostage_spawn_defender" );
	}
	else
	{
		maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_sd_spawn_attacker" );
		maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_sd_spawn_defender" );
	}
	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );

	allowed[0] = "hostage";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "kill", 50 );
	maps\mp\gametypes\_rank::registerScoreInfo( "hostage_rescue", 300 );

	level thread hostage_main();
}

getSpawnPoint()
{
	if ( level.hostageOwnSpawns )
		name = "mp_hostage_spawn_attacker";
	else
		name = "mp_sd_spawn_attacker";
	if ( self.pers["team"] == game["defenders"] )
	{
		if ( level.hostageOwnSpawns )
			name = "mp_hostage_spawn_defender";
		else
			name = "mp_sd_spawn_defender";
	}
	spawnPoints = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( name );
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_Random( spawnPoints );
}

// the last round of the match with round wins level (5-5 under 3.19's defaults): one hostage, first rescue wins
hostage_isOvertime()
{
	limit = getWatchedDvar( "roundlimit" );
	if ( limit <= 1 || game["roundsPlayed"] != limit - 1 )
		return false;
	return game["roundsWon"]["allies"] == game["roundsWon"]["axis"];
}

hostage_main()
{
	level endon( "game_ended" );

	// rescue area: the "hostage" brush near the attacker spawns, else the attacker spawn centre
	level.hostageRescueOrigin = undefined;
	attackSpawns = [];
	if ( level.hostageOwnSpawns )
		attackSpawns = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( "mp_hostage_spawn_attacker" );
	if ( !attackSpawns.size )
		attackSpawns = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( "mp_sd_spawn_attacker" );
	centre = ( 0, 0, 0 );
	foreach ( s in attackSpawns )
		centre += s.origin;
	if ( attackSpawns.size )
		centre = centre * ( 1.0 / attackSpawns.size );
	level.hostageRescueOrigin = centre;
	foreach ( b in getEntArray( "script_brushmodel", "classname" ) )
	{
		if ( isDefined( b.script_gameobjectname ) && b.script_gameobjectname == "hostage" && distance( b.origin, centre ) < 1024 )
			level.hostageRescueOrigin = b.origin;
	}

	spots = [];
	if ( hostage_isOvertime() )
		spots = getEntArray( "hostage_overtime", "targetname" );
	if ( !spots.size )
		spots = getEntArray( "civ_spawner", "targetname" );
	if ( !spots.size )
	{
		codolPrintLn( "hostage: map " + getDvar( "mapname" ) + " has no civ_spawner, ending the game" );
		gameFlagWait( "prematch_done" );
		thread maps\mp\gametypes\_gamelogic::endGame( "tie", game["strings"]["round_draw"] );
		return;
	}

	level.hostages = [];
	foreach ( spot in spots )
	{
		trace = bulletTrace( spot.origin + ( 0, 0, 32 ), spot.origin - ( 0, 0, 256 ), false, undefined );
		h = spawn( "script_model", trace["position"] );
		h setModel( level.hostageModel );
		h.state = "bound";
		h.rescuer = undefined;
		level.hostages[ level.hostages.size ] = h;
	}
	level.hostagesLeft = level.hostages.size;

	gameFlagWait( "prematch_done" );
	while ( !( isDefined( level.gameEnded ) && level.gameEnded ) )
	{
		wait 0.25;
		foreach ( h in level.hostages )
		{
			if ( h.state == "bound" )
				h hostage_checkDefuse();
			else if ( h.state == "following" )
				h hostage_follow();
		}
	}
}

hostage_checkDefuse()
{
	foreach ( player in level.players )
	{
		if ( !isAlive( player ) || player.pers["team"] != game["attackers"] )
			continue;
		if ( distanceSquared( player.origin, self.origin ) > 72 * 72 )
			continue;
		if ( !player r1m_usePressed() )
			continue;
		if ( isDefined( player.hostageDefusing ) )
			continue;
		player thread hostage_defuse( self );
		return;
	}
}

hostage_defuse( h )
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );
	self.hostageDefusing = true;
	self iPrintLnBold( &"HOSTAGE_INTERACT_DEFUSE" );
	start = getTime();
	while ( getTime() - start < level.hostageDefuseTime * 1000 )
	{
		wait 0.1;
		if ( !self r1m_usePressed() || distanceSquared( self.origin, h.origin ) > 96 * 96 || h.state != "bound" )
		{
			self.hostageDefusing = undefined;
			return;
		}
	}
	self.hostageDefusing = undefined;
	h.state = "following";
	h.rescuer = self;
	self playLocalSound( "mp_bomb_defuse" );
	playSoundOnPlayers( "mp_war_objective_taken", game["attackers"] );
	playSoundOnPlayers( "mp_war_objective_lost", game["defenders"] );
}

hostage_follow()
{
	r = self.rescuer;
	if ( !isDefined( r ) || !isAlive( r ) )
	{
		// a freed hostage whose rescuer fell waits for another attacker
		self.rescuer = undefined;
		foreach ( player in level.players )
		{
			if ( isAlive( player ) && player.pers["team"] == game["attackers"] && distanceSquared( player.origin, self.origin ) < 96 * 96 )
			{
				self.rescuer = player;
				break;
			}
		}
		return;
	}
	if ( distanceSquared( r.origin, self.origin ) > 80 * 80 )
	{
		dir = vectorNormalize( r.origin - self.origin );
		target = r.origin - dir * 64;
		trace = bulletTrace( target + ( 0, 0, 32 ), target - ( 0, 0, 256 ), false, self );
		self moveTo( trace["position"], 0.25 );
	}
	if ( distanceSquared( self.origin, level.hostageRescueOrigin ) < 256 * 256 )
		self hostage_rescued( r );
}

hostage_rescued( rescuer )
{
	self.state = "rescued";
	game["hostageRescued"][ game["attackers"] ]++;
	maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( game["attackers"], 1 );
	maps\mp\gametypes\_gamescore::givePlayerScore( "hostage_rescue", rescuer, undefined );
	playSoundOnPlayers( "mp_enemy_obj_captured" );
	// hidden, not deleted: hostage_main still walks level.hostages
	self hide();
	level.hostagesLeft--;
	if ( level.hostagesLeft <= 0 || hostage_isOvertime() )
		hostage_endRound( game["attackers"], game["strings"]["score_limit_reached"] );
}

hostage_endRound( winner, reason )
{
	if ( isDefined( level.hostageRoundOver ) )
		return;
	level.hostageRoundOver = true;

	if ( !isDefined( reason ) )
		reason = game["strings"]["round_draw"];
	// each round goes to its winner; the engine's round and win limits end the match (3.19 rules). The old
	// setDvar( "scr_hostage_roundlimit", 3 ) for an overtime round came after the watched-dvar cache, so it did
	// not take effect that match and leaked into the next one.
	thread maps\mp\gametypes\_gamelogic::endGame( winner, reason );
}

onDeadEvent( team )
{
	if ( team == "all" )
		hostage_endRound( game["defenders"], game["strings"]["round_draw"] );
	else if ( team == game["attackers"] )
		hostage_endRound( game["defenders"], game["strings"][ team + "_eliminated" ] );
	else
		hostage_endRound( game["attackers"], game["strings"][ team + "_eliminated" ] );
}

onOneLeftEvent( team )
{
}

onTimeLimit()
{
	hostage_endRound( game["defenders"], game["strings"]["time_limit_reached"] );
}
