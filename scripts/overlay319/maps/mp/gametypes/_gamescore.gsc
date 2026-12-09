// Clean-room multiplayer scoring, team score, assist, and leaderboard placement module.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\_utility;

getHighestScoringPlayer()
{
	updatePlacement();
	if ( !level.placement[ "all" ].size )
		return undefined;

	return level.placement[ "all" ][ 0 ];
}

getLosingPlayers()
{
	updatePlacement();
	players = level.placement[ "all" ];
	losers = [];
	for ( i = 1; i < players.size; i++ )
		losers[ losers.size ] = players[ i ];
	return losers;
}

givePlayerScore( event, player, victim )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
		return;

	score = maps\mp\gametypes\_rank::getScoreInfoValue( event );
	if ( !isDefined( score ) || score == 0 )
		return;

	oldScore = player.pers[ "score" ];
	onPlayerScore( event, player, victim );
	newScore = player.pers[ "score" ];

	if ( oldScore == newScore )
		return;

	player.score = newScore;
	if ( !level.teamBased )
		player thread sendUpdatedDMScores();

	player maps\mp\gametypes\_gamelogic::checkPlayerScoreLimitSoon();
	if ( !level.teamBased && player maps\mp\gametypes\_gamelogic::checkScoreLimit() )
		player.finalKill = true;
	if ( isDefined( level.onPlayerScore ) )
		player [[ level.onPlayerScore ]]( event, player, victim );
}

onPlayerScore( event, player, victim )
{
	score = maps\mp\gametypes\_rank::getScoreInfoValue( event );
	if ( !isDefined( score ) )
		return;

	player.pers[ "score" ] += score;
}

_setPlayerScore( player, score )
{
	if ( score == player.pers[ "score" ] )
		return;

	player.pers[ "score" ] = score;
	player.score = score;

	if ( !level.teamBased )
	{
		player thread sendUpdatedDMScores();
		player maps\mp\gametypes\_gamelogic::checkScoreLimit();
	}
}

_getPlayerScore( player )
{
	return player.pers[ "score" ];
}

giveTeamScoreForObjective( team, score )
{
	if ( !isDefined( team ) || ( team != "allies" && team != "axis" ) )
		return;

	score *= level.objectivePointsMod;
	_setTeamScore( team, _getTeamScore( team ) + int( score ) );

	isWinning = getWinningTeam();
	if ( !level.splitScreen && isWinning != "none" && isWinning != level.wasWinning && getTime() - level.lastStatusTime > 5000 )
	{
		level.lastStatusTime = getTime();
		level.wasWinning = isWinning;
	}
}

_setTeamScore( team, teamScore )
{
	if ( teamScore == game[ "teamScores" ][ team ] )
		return;

	game[ "teamScores" ][ team ] = teamScore;
	updateTeamScore( team );

	if ( game[ "state" ] == "postgame" )
		return;

	level thread maps\mp\gametypes\_gamelogic::checkScoreLimit();
}

updateTeamScore( team )
{
	teamScore = _getTeamScore( team );
	if ( level.roundLimit > 1 )
		teamScore = game[ "roundsWon" ][ team ];

	setTeamScore( team, teamScore );
}

_getTeamScore( team )
{
	return game[ "teamScores" ][ team ];
}

getWinningTeam()
{
	if ( game[ "teamScores" ][ "allies" ] > game[ "teamScores" ][ "axis" ] )
		return "allies";
	if ( game[ "teamScores" ][ "axis" ] > game[ "teamScores" ][ "allies" ] )
		return "axis";
	return "none";
}

sendUpdatedDMScores()
{
	level notify( "updating_dm_scores" );
	level endon( "updating_dm_scores" );
	wait( 0.05 );
	updatePlacement();
}

initialDMScoreUpdate()
{
	wait( 0.2 );
	updatePlacement();
}

removeDisconnectedPlayerFromPlacement()
{
	if ( !isDefined( level.placement ) )
		return;

	teams = [];
	teams[ 0 ] = "all";
	teams[ 1 ] = "allies";
	teams[ 2 ] = "axis";

	for ( t = 0; t < teams.size; t++ )
	{
		key = teams[ t ];
		if ( !isDefined( level.placement[ key ] ) )
			continue;

		cleaned = [];
		for ( i = 0; i < level.placement[ key ].size; i++ )
		{
			if ( isDefined( level.placement[ key ][ i ] ) && level.placement[ key ][ i ] != self )
				cleaned[ cleaned.size ] = level.placement[ key ][ i ];
		}
		level.placement[ key ] = cleaned;
	}
}

updatePlacement()
{
	prof_begin( "updatePlacement" );

	if ( !isDefined( level.players ) || !level.players.size )
	{
		level.placement[ "all" ] = [];
		level.placement[ "allies" ] = [];
		level.placement[ "axis" ] = [];
		prof_end( "updatePlacement" );
		return;
	}

	placementAll = [];
	foreach ( player in level.players )
	{
		if ( isDefined( player.connectedPostGame ) || ( player.pers[ "team" ] != "allies" && player.pers[ "team" ] != "axis" ) )
			continue;
		placementAll[ placementAll.size ] = player;
	}

	for ( i = 1; i < placementAll.size; i++ )
	{
		player = placementAll[ i ];
		playerScore = player.score;
		for ( j = i - 1; j >= 0 && ( playerScore > placementAll[ j ].score || ( playerScore == placementAll[ j ].score && player.deaths < placementAll[ j ].deaths ) ); j-- )
			placementAll[ j + 1 ] = placementAll[ j ];
		placementAll[ j + 1 ] = player;
	}

	level.placement[ "all" ] = placementAll;

	if ( level.teamBased )
	{
		allies = [];
		axis = [];
		for ( i = 0; i < placementAll.size; i++ )
		{
			if ( placementAll[ i ].pers[ "team" ] == "allies" )
				allies[ allies.size ] = placementAll[ i ];
			else if ( placementAll[ i ].pers[ "team" ] == "axis" )
				axis[ axis.size ] = placementAll[ i ];
		}
		level.placement[ "allies" ] = allies;
		level.placement[ "axis" ] = axis;
	}

	prof_end( "updatePlacement" );
}

processAssist( killedplayer )
{
	self endon( "disconnect" );
	killedplayer endon( "disconnect" );

	wait( 0.05 );
	self.assists++;
	self.pers[ "assists" ] = self.assists;
	givePlayerScore( "assist", self, killedplayer );
	self thread maps\mp\gametypes\_rank::giveRankXP( "assist" );
}

processShieldAssist( killedplayer )
{
	self endon( "disconnect" );
	killedplayer endon( "disconnect" );

	wait( 0.05 );
	self.assists++;
	self.pers[ "assists" ] = self.assists;
	givePlayerScore( "assist", self, killedplayer );
	self thread maps\mp\gametypes\_rank::giveRankXP( "assist" );
}
