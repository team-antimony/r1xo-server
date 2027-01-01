#include maps\mp\_utility;
#include common_scripts\utility;
/*
	Team rules shared by infect.gsc and borg.gsc on the 3.19 server (axis = infected / machines, allies = survivors /
	humans). Modelled on IW6 infect.gsc (onPlayerConnect, getSpawnPoint, chooseFirstInfected, onPlayerKilled,
	monitorDisconnect):

	- Nobody picks a team. Everyone plays as a survivor until the first infected is chosen; after that a survivor
	  who dies, by any cause, is infected for the rest of the match. A late joiner is a survivor; someone infected
	  who leaves and comes back (same guid) is infected again. Team menu choices and the balancer are ignored.
	- The first infected is drawn from the survivors who have spawned, once the grace period is over and at
	  least two are playing, and respawns on the infected side instead of keeping the survivor loadout.
	- The infected win when no survivor is left (converted, left or went spectating). If the infected all leave,
	  a new first infected is drawn, or the last survivor wins when only one is left.
	- Team scores are the team sizes, as in IW6.

	Deviations from IW6 kept on purpose: no gamemode loadouts (both sides play their own class, as before), no
	countdown omnvars or final-survivor UAV (3.19's client has no infect HUD on this server), and the first
	infected is only drawn with two or more players, so a lone player is not converted with no one to hunt.
*/

inf_setup()
{
	level.onPlayerKilled = ::inf_onPlayerKilled;
	level.onTimeLimit = ::inf_onTimeLimit;
	level.getSpawnPoint = ::inf_getSpawnPoint;
	level.autoassign = ::inf_menuAutoAssign;
	level.allies = ::inf_menuAutoAssign;
	level.axis = ::inf_menuAutoAssign;

	level.inf_chosen = false;
	// per round: level survives a reconnect within the round, and a new round starts everyone as a survivor
	level.inf_players = [];
}


inf_configureMode( objText, hintText )
{
	if ( getDvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 5, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 5000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 0 );

	level.teamBased = true;
	level.inf_objText = objText;
	level.inf_hintText = hintText;
	level.onStartGameType = ::inf_startDefaultGameType;
	inf_setup();

	game["dialog"]["gametype"] = "tm_death";
}


inf_startDefaultGameType()
{
	setClientNameMode( "auto_change" );

	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setObjectiveText( "allies", level.inf_objText );
	setObjectiveText( "axis", level.inf_objText );
	setObjectiveScoreText( "allies", level.inf_objText );
	setObjectiveScoreText( "axis", level.inf_objText );
	setObjectiveHintText( "allies", level.inf_hintText );
	setObjectiveHintText( "axis", level.inf_hintText );

	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_allies_start" );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_axis_start" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_tdm_spawn" );

	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );

	allowed[0] = level.gameType;
	maps\mp\gametypes\_gameobjects::main( allowed );

	inf_start();
}


inf_start()
{
	level thread inf_chooseFirstInfected();
	level thread inf_watchTeams();
}


// a returning human keeps their guid; a bot's guid follows its client slot (a new bot in a freed slot had the
// kicked bot's guid in a test), so bots go by name
inf_key()
{
	if ( self isBot() || isDefined( self.pers["codolCombatBot"] ) || isDefined( self.pers["isBot"] ) || !isDefined( self.guid ) || self.guid == "" )
		return "name:" + self.name;
	return self.guid;
}


inf_wantedTeam()
{
	if ( isDefined( level.inf_players[ self inf_key() ] ) )
		return "axis";
	return "allies";
}


// a player's team is decided here, not by the menu or the balancer
inf_menuAutoAssign()
{
	self closeMenus();

	team = self inf_wantedTeam();
	if ( isDefined( self.pers["team"] ) && self.pers["team"] == team && ( self.sessionstate == "playing" || self.sessionstate == "dead" ) )
	{
		self maps\mp\gametypes\_menus::beginClassChoice();
		return;
	}

	if ( isDefined( self.pers["team"] ) && self.sessionstate == "playing" )
	{
		self.switching_teams = true;
		self.joining_team = team;
		self.leaving_team = self.pers["team"];
		self suicide();
	}

	self maps\mp\gametypes\_menus::addToTeam( team );
	self.pers["class"] = undefined;
	self.class = undefined;

	if ( !isAlive( self ) )
		self.statusicon = "hud_status_dead";

	self notify( "end_respawn" );
	self maps\mp\gametypes\_menus::beginClassChoice();
}


inf_getSpawnPoint()
{
	// every way onto a team (menu, class pick from spectator, bots) ends in a spawn: put the player right here
	team = self inf_wantedTeam();
	if ( self.pers["team"] != team )
		self maps\mp\gametypes\_menus::addToTeam( team );

	if ( level.inGracePeriod )
	{
		spawnPoints = maps\mp\gametypes\_spawnlogic::getSpawnpointArray( "mp_tdm_spawn_" + team + "_start" );
		return maps\mp\gametypes\_spawnlogic::getSpawnpoint_Random( spawnPoints );
	}
	spawnPoints = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( team );
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_NearTeam( spawnPoints );
}


inf_teamSize( team )
{
	size = 0;
	foreach ( player in level.players )
	{
		if ( isDefined( player.pers["team"] ) && player.pers["team"] == team )
			size++;
	}
	return size;
}


inf_updateTeamScores()
{
	foreach ( team in strTok( "allies axis", " " ) )
	{
		size = inf_teamSize( team );
		game["teamScores"][ team ] = size;
		setTeamScore( team, size );
	}
}


inf_chooseFirstInfected()
{
	level endon( "game_ended" );
	level notify( "inf_choose" );
	level endon( "inf_choose" );

	gameFlagWait( "prematch_done" );
	while ( level.inGracePeriod )
		wait 0.5;

	for ( ;; )
	{
		possible = [];
		foreach ( player in level.players )
		{
			if ( !isDefined( player.pers["team"] ) || player.pers["team"] != "allies" || !player.hasSpawned )
				continue;
			possible[ possible.size ] = player;
		}
		if ( possible.size >= 2 )
			break;
		wait 1;
	}

	first = possible[ randomInt( possible.size ) ];
	codolPrintLn( "infect: first infected " + first.name + " of " + possible.size );
	first inf_setFirstInfected();
}


// IW6 setFirstInfected: wait until the player can be moved, then respawn them on the infected side
inf_setFirstInfected()
{
	self endon( "disconnect" );
	level endon( "game_ended" );

	while ( !isReallyAlive( self ) || self isUsingRemote() || ( !self isOnGround() && !self isOnLadder() ) )
		wait 0.05;

	level.inf_players[ self inf_key() ] = true;
	// the alive count belongs to the team the player leaves; spawnPlayer adds them to the new one
	level.aliveCount[ self.team ]--;
	self maps\mp\gametypes\_menus::addToTeam( "axis" );
	self maps\mp\gametypes\_weapons::detach_all_weapons();
	self thread maps\mp\gametypes\_playerlogic::spawnPlayer();

	level.inf_chosen = true;
	inf_updateTeamScores();
	playSoundOnPlayers( "mp_enemy_obj_captured" );
	foreach ( player in level.players )
		player iPrintLnBold( self.name + " is infected" );
}


inf_onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( !level.inf_chosen || isDefined( self.switching_teams ) )
		return;
	if ( !isDefined( self.pers["team"] ) || self.pers["team"] != "allies" )
		return;

	// IW6: any death of a survivor converts them, a suicide or a fall included
	level.inf_players[ self inf_key() ] = true;
	self maps\mp\gametypes\_menus::addToTeam( "axis" );
	inf_updateTeamScores();

	if ( isPlayer( attacker ) && attacker != self )
		codolPrintLn( "infect: " + attacker.name + " infected " + self.name + ", " + inf_teamSize( "allies" ) + " survivor(s) left" );
	else
		codolPrintLn( "infect: " + self.name + " died and is infected, " + inf_teamSize( "allies" ) + " survivor(s) left" );

	if ( inf_teamSize( "allies" ) == 1 )
		playSoundOnPlayers( "mp_obj_captured" );
}


// IW6 monitorDisconnect, as one level loop: it also covers players who leave a team for spectating
inf_watchTeams()
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );

	for ( ;; )
	{
		wait 0.25;
		if ( !level.inf_chosen )
			continue;

		inf_updateTeamScores();
		survivors = inf_teamSize( "allies" );
		infected = inf_teamSize( "axis" );

		if ( !survivors )
		{
			codolPrintLn( "infect: no survivor left, infected win" );
			thread maps\mp\gametypes\_gamelogic::endGame( "axis", game["strings"]["allies_eliminated"] );
			return;
		}
		if ( !infected )
		{
			if ( survivors == 1 )
			{
				codolPrintLn( "infect: every infected left, the last survivor wins" );
				thread maps\mp\gametypes\_gamelogic::endGame( "allies", game["strings"]["axis_eliminated"] );
				return;
			}
			codolPrintLn( "infect: every infected left, drawing a new first infected" );
			level.inf_chosen = false;
			level thread inf_chooseFirstInfected();
		}
	}
}


// survivors left when the clock runs out have survived
inf_onTimeLimit()
{
	if ( inf_teamSize( "allies" ) )
		thread maps\mp\gametypes\_gamelogic::endGame( "allies", game["strings"]["time_limit_reached"] );
	else
		thread maps\mp\gametypes\_gamelogic::endGame( "axis", game["strings"]["time_limit_reached"] );
}
