// Clean-room multiplayer announcer dialog & match music controller.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	initVoiceAndMusicAliases();
	initCoreDialogAliases();
	initObjectiveDialogAliases();
	normalizeGametypeDialog();

	if ( isDefined( level.disableMusicAndDialog ) && level.disableMusicAndDialog )
		return;

	level thread watchPlayerConnect();
	level thread watchLastAlive();
	level thread runMusicController();
	level thread watchGameEnded();
	level thread watchRoundSwitch();
}

initVoiceAndMusicAliases()
{
	alliesPrefix = maps\mp\gametypes\_teams::getTeamVoicePrefix( "allies" );
	axisPrefix = maps\mp\gametypes\_teams::getTeamVoicePrefix( "axis" );
	if ( !isDefined( alliesPrefix ) || alliesPrefix == "" )
		alliesPrefix = "UK_";
	if ( !isDefined( axisPrefix ) || axisPrefix == "" )
		axisPrefix = "AB_";

	// Announcer aliases use the faction prefix + "1mc_" (e.g. UK_1mc_mission_success).
	game[ "voice" ][ "allies" ] = alliesPrefix + "1mc_";
	game[ "voice" ][ "axis" ] = axisPrefix + "1mc_";

	game[ "music" ][ "spawn_allies" ] = alliesPrefix + "spawn_music";
	game[ "music" ][ "defeat_allies" ] = alliesPrefix + "defeat_music";
	game[ "music" ][ "victory_allies" ] = alliesPrefix + "victory_music";
	game[ "music" ][ "winning_allies" ] = alliesPrefix + "winning_music";
	game[ "music" ][ "losing_allies" ] = alliesPrefix + "losing_music";

	game[ "music" ][ "spawn_axis" ] = axisPrefix + "spawn_music";
	game[ "music" ][ "defeat_axis" ] = axisPrefix + "defeat_music";
	game[ "music" ][ "victory_axis" ] = axisPrefix + "victory_music";
	game[ "music" ][ "winning_axis" ] = axisPrefix + "winning_music";
	game[ "music" ][ "losing_axis" ] = axisPrefix + "losing_music";

	// Verified against 3.19 NCS (ncs_snd_common_gametype_mp): 3.19 ships per-faction
	// defeat_music and a single multi-variant mp_suspense alias (no mp_defeat or _01..06).
	game[ "music" ][ "defeat" ] = alliesPrefix + "defeat_music";
	game[ "music" ][ "victory_spectator" ] = alliesPrefix + "defeat_music";
	game[ "music" ][ "winning_time" ] = "mp_time_running_out_winning";
	game[ "music" ][ "losing_time" ] = "mp_time_running_out_losing";
	game[ "music" ][ "winning_score" ] = "mp_time_running_out_winning";
	game[ "music" ][ "losing_score" ] = "mp_time_running_out_losing";
	game[ "music" ][ "victory_tie" ] = alliesPrefix + "defeat_music";
	game[ "music" ][ "nuke_music" ] = "nuke_music";

	game[ "music" ][ "suspense" ] = [];
	game[ "music" ][ "suspense" ][ 0 ] = "mp_suspense";
}

initCoreDialogAliases()
{
	game[ "dialog" ][ "mission_success" ] = "mission_success";
	game[ "dialog" ][ "mission_failure" ] = "mission_fail";
	game[ "dialog" ][ "mission_draw" ] = "draw";
	game[ "dialog" ][ "round_success" ] = "encourage_win";
	game[ "dialog" ][ "round_failure" ] = "encourage_lost";
	game[ "dialog" ][ "round_draw" ] = "draw";
	game[ "dialog" ][ "timesup" ] = "timesup";
	game[ "dialog" ][ "winning_time" ] = "winning";
	game[ "dialog" ][ "losing_time" ] = "losing";
	game[ "dialog" ][ "winning_score" ] = "winning_fight";
	game[ "dialog" ][ "losing_score" ] = "losing_fight";
	game[ "dialog" ][ "lead_lost" ] = "lead_lost";
	game[ "dialog" ][ "lead_tied" ] = "tied";
	game[ "dialog" ][ "lead_taken" ] = "lead_taken";
	game[ "dialog" ][ "last_alive" ] = "lastalive";
	game[ "dialog" ][ "boost" ] = "boost";

	if ( !isDefined( game[ "dialog" ][ "offense_obj" ] ) )
		game[ "dialog" ][ "offense_obj" ] = "boost";
	if ( !isDefined( game[ "dialog" ][ "defense_obj" ] ) )
		game[ "dialog" ][ "defense_obj" ] = "boost";

	// 3.19 NCS ships clsh_hardcore; unshipped IW4 lines map to "null" so queue items drain cleanly.
	game[ "dialog" ][ "hardcore" ] = "clsh_hardcore";
	game[ "dialog" ][ "highspeed" ] = "null";
	game[ "dialog" ][ "tactical" ] = "null";
	game[ "dialog" ][ "challenge" ] = "null";
	game[ "dialog" ][ "promotion" ] = "null";
	game[ "dialog" ][ "halftime" ] = "halftime";
	game[ "dialog" ][ "overtime" ] = "overtime";
	game[ "dialog" ][ "side_switch" ] = "switching";
	game[ "dialog" ][ "destroy_sentry" ] = "sentry_destroyed";
	game[ "dialog" ][ "sentry_gone" ] = "sentry_gone";
	game[ "dialog" ][ "sentry_destroyed" ] = "sentry_destroyed";
	game[ "dialog" ][ "ti_gone" ] = "ti_cancelled";
	game[ "dialog" ][ "ti_destroyed" ] = "ti_blocked";
}

initObjectiveDialogAliases()
{
	// Verified against 3.19 NCS (uk_1mc_* / ab_1mc_*).
	game[ "dialog" ][ "bomb_taken" ] = "achieve_bomb";
	game[ "dialog" ][ "bomb_lost" ] = "bomb_lost";
	game[ "dialog" ][ "bomb_defused" ] = "bomb_defused";
	game[ "dialog" ][ "bomb_planted" ] = "bomb_planted";
	game[ "dialog" ][ "obj_taken" ] = "objective_complete";
	game[ "dialog" ][ "obj_lost" ] = "objective_lost";
	game[ "dialog" ][ "obj_defend" ] = "obj_defend";
	game[ "dialog" ][ "obj_destroy" ] = "obj_destroy";
	game[ "dialog" ][ "obj_capture" ] = "capture_obj";
	game[ "dialog" ][ "objs_capture" ] = "capture_objs";
	game[ "dialog" ][ "hq_located" ] = "hq_located";
	game[ "dialog" ][ "hq_enemy_captured" ] = "hq_captured";
	game[ "dialog" ][ "hq_enemy_destroyed" ] = "hq_destroyed";
	game[ "dialog" ][ "hq_secured" ] = "hq_secured";
	game[ "dialog" ][ "hq_offline" ] = "hq_offline";
	game[ "dialog" ][ "hq_online" ] = "hq_online";
	game[ "dialog" ][ "move_to_new" ] = "new_positions";
	game[ "dialog" ][ "push_forward" ] = "pushforward";
	game[ "dialog" ][ "attack" ] = "capture_obj";
	game[ "dialog" ][ "defend" ] = "obj_defend";
	game[ "dialog" ][ "offense" ] = "capture_obj";
	game[ "dialog" ][ "defense" ] = "obj_defend";
	game[ "dialog" ][ "flag_taken" ] = "ourflag";
	game[ "dialog" ][ "flag_dropped" ] = "ourflag_drop";
	game[ "dialog" ][ "flag_returned" ] = "ourflag_return";
	game[ "dialog" ][ "flag_captured" ] = "ourflag_capt";
	game[ "dialog" ][ "flag_getback" ] = "getback_ourflag";
	game[ "dialog" ][ "enemy_flag_bringhome" ] = "enemyflag_tobase";
	game[ "dialog" ][ "enemy_flag_taken" ] = "enemyflag";
	game[ "dialog" ][ "enemy_flag_dropped" ] = "enemyflag_drop";
	game[ "dialog" ][ "enemy_flag_returned" ] = "enemyflag_return";
	game[ "dialog" ][ "enemy_flag_captured" ] = "enemyflag_capt";
	initDominationDialogAliases();
}

initDominationDialogAliases()
{
	game[ "dialog" ][ "capturing_a" ] = "capturing_a";
	game[ "dialog" ][ "capturing_b" ] = "capturing_b";
	game[ "dialog" ][ "capturing_c" ] = "capturing_c";
	game[ "dialog" ][ "captured_a" ] = "capture_a";
	game[ "dialog" ][ "captured_b" ] = "capture_b";
	game[ "dialog" ][ "captured_c" ] = "capture_c";
	game[ "dialog" ][ "securing_a" ] = "securing_a";
	game[ "dialog" ][ "securing_b" ] = "securing_b";
	game[ "dialog" ][ "securing_c" ] = "securing_c";
	game[ "dialog" ][ "secured_a" ] = "secure_a";
	game[ "dialog" ][ "secured_b" ] = "secure_b";
	game[ "dialog" ][ "secured_c" ] = "secure_c";
	game[ "dialog" ][ "losing_a" ] = "losing_a";
	game[ "dialog" ][ "losing_b" ] = "losing_b";
	game[ "dialog" ][ "losing_c" ] = "losing_c";
	game[ "dialog" ][ "lost_a" ] = "lost_a";
	game[ "dialog" ][ "lost_b" ] = "lost_b";
	game[ "dialog" ][ "lost_c" ] = "lost_c";
	game[ "dialog" ][ "enemy_taking_a" ] = "enemy_take_a";
	game[ "dialog" ][ "enemy_taking_b" ] = "enemy_take_b";
	game[ "dialog" ][ "enemy_taking_c" ] = "enemy_take_c";
	game[ "dialog" ][ "enemy_has_a" ] = "enemy_has_a";
	game[ "dialog" ][ "enemy_has_b" ] = "enemy_has_b";
	game[ "dialog" ][ "enemy_has_c" ] = "enemy_has_c";
	game[ "dialog" ][ "lost_all" ] = "take_positions";
	game[ "dialog" ][ "secure_all" ] = "positions_lock";
}

// Map legacy IW4 gametype dialog tokens and CoDOL mode ids onto verified 3.19 NCS suffixes.
normalizeGametypeDialog()
{
	hc = getDvarInt( "g_hardcore" ) != 0;
	modeAlias = resolveModeSpecificDialog( level.gameType, hc );
	if ( isDefined( modeAlias ) )
	{
		game[ "dialog" ][ "gametype" ] = modeAlias;
		return;
	}

	if ( !isDefined( game[ "dialog" ][ "gametype" ] ) )
		return;

	raw = game[ "dialog" ][ "gametype" ];
	switch ( raw )
	{
		case "tm_death":
		case "thirdp_tm_death":
		case "dh_tm_death":
		case "tm_death_pro":
			game[ "dialog" ][ "gametype" ] = "tm_deathmatch";
			break;
		case "hc_tm_death":
			game[ "dialog" ][ "gametype" ] = "hc_team_dm";
			break;
		case "freeforall":
		case "thirdp_freeforall":
		case "dh_freeforall":
		case "freeforall_pro":
			game[ "dialog" ][ "gametype" ] = "free_for_all";
			break;
		case "hc_freeforall":
			game[ "dialog" ][ "gametype" ] = "hc_free_for_all";
			break;
		case "captureflag":
		case "thirdp_captureflag":
		case "dh_captureflag":
		case "captureflag_pro":
			game[ "dialog" ][ "gametype" ] = "capture_flag";
			break;
		case "hc_captureflag":
			game[ "dialog" ][ "gametype" ] = "hc_capture_flag";
			break;
		case "searchdestroy":
		case "thirdp_searchdestroy":
		case "dh_searchdestroy":
		case "searchdestroy_pro":
			game[ "dialog" ][ "gametype" ] = "search_destroy";
			break;
		case "hc_searchdestroy":
			game[ "dialog" ][ "gametype" ] = "hc_search_destroy";
			break;
		case "hc_headquarters":
			game[ "dialog" ][ "gametype" ] = "hc_hq";
			break;
		default:
			break;
	}
}

resolveModeSpecificDialog( gameType, hc )
{
	if ( !isDefined( gameType ) )
		return undefined;

	switch ( gameType )
	{
		case "cha":
			if ( hc )
				return "hc_charge";
			return "charge";
		case "conf":
			if ( hc )
				return "hc_kill_confirmed";
			return "kill_confirmed";
		case "sr":
			if ( hc )
				return "hc_search_rescue";
			return "search_rescue";
		case "sdp":
			return "search_destroy_plus";
		case "gun":
			return "gungame";
		case "infect":
			if ( hc )
				return "hc_infected";
			return "infected";
		case "hp":
			if ( hc )
				return "hc_hp";
			return "hp";
		case "clash":
			if ( hc )
				return "clsh_hardcore";
			return "clsh_tdm";
		default:
			return undefined;
	}
}

watchPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread playIntroAudioOnSpawn();
	}
}

playIntroAudioOnSpawn()
{
	self endon( "disconnect" );
	self waittill( "spawned_player" );

	team = self.team;
	if ( !isDefined( team ) || ( team != "allies" && team != "axis" ) )
		return;

	if ( !level.splitscreen || !isDefined( level.playedStartingMusic ) )
	{
		self playLocalSound( game[ "music" ][ "spawn_" + team ] );
		if ( level.splitscreen )
			level.playedStartingMusic = true;
	}

	if ( isDefined( game[ "dialog" ][ "gametype" ] ) && ( !level.splitscreen || self == level.players[ 0 ] ) )
		self leaderDialogOnPlayer( "gametype" );

	gameFlagWait( "prematch_done" );

	if ( isDefined( game[ "attackers" ] ) && self.team == game[ "attackers" ] )
		self leaderDialogOnPlayer( "offense_obj", "introboost" );
	else
		self leaderDialogOnPlayer( "defense_obj", "introboost" );
}

watchLastAlive()
{
	level endon( "game_ended" );

	level waittill( "last_alive", player );
	if ( isDefined( player ) && isAlive( player ) )
		player leaderDialogOnPlayer( "last_alive" );
}

watchRoundSwitch()
{
	level waittill( "round_switch", switchType );

	dialogKey = "side_switch";
	if ( switchType == "halftime" )
		dialogKey = "halftime";
	else if ( switchType == "overtime" )
		dialogKey = "overtime";

	foreach ( player in level.players )
		player leaderDialogOnPlayer( dialogKey );
}

watchGameEnded()
{
	level thread watchRoundWinnerDialog();
	level thread watchGameWinnerDialog();

	level waittill( "game_win", winner );

	if ( isDefined( level.nukeDetonated ) )
	{
		if ( !level.splitscreen )
			playSoundOnPlayers( game[ "music" ][ "nuke_music" ] );
		else if ( level.players.size > 0 )
			level.players[ 0 ] playLocalSound( game[ "music" ][ "nuke_music" ] );
		return;
	}

	if ( level.teamBased )
	{
		playTeamOutcomeMusic( winner );
		return;
	}

	playFfaOutcomeMusic( winner );
}

playTeamOutcomeMusic( winner )
{
	if ( isDefined( winner ) && winner == "allies" )
	{
		playSoundOnPlayers( game[ "music" ][ "victory_allies" ], "allies" );
		if ( !level.splitscreen )
			playSoundOnPlayers( game[ "music" ][ "defeat_axis" ], "axis" );
	}
	else if ( isDefined( winner ) && winner == "axis" )
	{
		playSoundOnPlayers( game[ "music" ][ "victory_axis" ], "axis" );
		if ( !level.splitscreen )
			playSoundOnPlayers( game[ "music" ][ "defeat_allies" ], "allies" );
	}
	else
	{
		playSoundOnPlayers( game[ "music" ][ "nuke_music" ] );
	}
}

playFfaOutcomeMusic( winner )
{
	foreach ( player in level.players )
	{
		pTeam = player.pers[ "team" ];
		if ( !isDefined( pTeam ) || ( pTeam != "allies" && pTeam != "axis" ) )
			player playLocalSound( game[ "music" ][ "nuke_music" ] );
		else if ( isDefined( winner ) && player == winner )
			player playLocalSound( game[ "music" ][ "victory_" + pTeam ] );
		else if ( !level.splitscreen )
			player playLocalSound( game[ "music" ][ "defeat_" + pTeam ] );
	}
}

watchRoundWinnerDialog()
{
	level waittill( "round_win", winner );

	delay = 0;
	if ( isDefined( level.roundEndDelay ) )
		delay = level.roundEndDelay / 4;
	if ( delay > 0 )
		wait( delay );

	if ( !isDefined( winner ) || isPlayer( winner ) || isDefined( level.nukeDetonated ) )
		return;

	if ( winner == "allies" )
	{
		leaderDialog( "round_success", "allies" );
		leaderDialog( "round_failure", "axis" );
	}
	else if ( winner == "axis" )
	{
		leaderDialog( "round_success", "axis" );
		leaderDialog( "round_failure", "allies" );
	}
}

watchGameWinnerDialog()
{
	level waittill( "game_win", winner );

	delay = 0;
	if ( isDefined( level.postRoundTime ) )
		delay = level.postRoundTime / 2;
	if ( delay > 0 )
		wait( delay );

	if ( !isDefined( winner ) || isPlayer( winner ) || isDefined( level.nukeDetonated ) )
		return;

	if ( winner == "allies" )
	{
		leaderDialog( "mission_success", "allies" );
		leaderDialog( "mission_failure", "axis" );
	}
	else if ( winner == "axis" )
	{
		leaderDialog( "mission_success", "axis" );
		leaderDialog( "mission_failure", "allies" );
	}
	else
	{
		leaderDialog( "mission_draw" );
	}
}

runMusicController()
{
	level endon( "game_ended" );

	if ( !level.hardcoreMode )
		thread playSuspenseMusicLoop();

	level waittill( "match_ending_soon", reason );
	if ( !isDefined( reason ) )
		return;

	roundLimit = getWatchedDvar( "roundlimit" );
	isFinalRound = ( roundLimit == 1 || ( isDefined( game[ "roundsPlayed" ] ) && game[ "roundsPlayed" ] == ( roundLimit - 1 ) ) );

	if ( !isFinalRound )
	{
		if ( !level.hardcoreMode )
			playSoundOnPlayers( game[ "music" ][ "losing_allies" ] );
		leaderDialog( "timesup" );
		return;
	}

	if ( level.splitscreen )
		return;

	if ( reason == "time" )
		playEndingSoonTimeAudio();
	else if ( reason == "score" )
		playEndingSoonScoreAudio();

	level waittill( "match_ending_very_soon" );
	leaderDialog( "timesup" );
}

playEndingSoonTimeAudio()
{
	if ( !level.teamBased )
	{
		if ( !level.hardcoreMode )
			playSoundOnPlayers( game[ "music" ][ "losing_time" ] );
		leaderDialog( "timesup" );
		return;
	}

	playTeamEndingLeadAudio( "winning_time", "losing_time" );
}

playEndingSoonScoreAudio()
{
	if ( level.teamBased )
	{
		playTeamEndingLeadAudio( "winning_score", "losing_score" );
		return;
	}

	winningPlayer = maps\mp\gametypes\_gamescore::getHighestScoringPlayer();
	losingPlayers = maps\mp\gametypes\_gamescore::getLosingPlayers();

	if ( isDefined( winningPlayer ) )
	{
		if ( !level.hardcoreMode )
			playFfaEndingLeadMusic( winningPlayer );
		winningPlayer leaderDialogOnPlayer( "winning_score" );
	}

	if ( isDefined( losingPlayers ) && losingPlayers.size > 0 )
		leaderDialogOnPlayers( "losing_score", losingPlayers );
}

playTeamEndingLeadAudio( winDialog, loseDialog )
{
	alliesScore = game[ "teamScores" ][ "allies" ];
	axisScore = game[ "teamScores" ][ "axis" ];

	if ( alliesScore > axisScore )
	{
		if ( !level.hardcoreMode )
		{
			playSoundOnPlayers( game[ "music" ][ "winning_allies" ], "allies" );
			playSoundOnPlayers( game[ "music" ][ "losing_axis" ], "axis" );
		}
		leaderDialog( winDialog, "allies" );
		leaderDialog( loseDialog, "axis" );
	}
	else if ( axisScore > alliesScore )
	{
		if ( !level.hardcoreMode )
		{
			playSoundOnPlayers( game[ "music" ][ "winning_axis" ], "axis" );
			playSoundOnPlayers( game[ "music" ][ "losing_allies" ], "allies" );
		}
		leaderDialog( winDialog, "axis" );
		leaderDialog( loseDialog, "allies" );
	}
}

playFfaEndingLeadMusic( winningPlayer )
{
	wTeam = winningPlayer.pers[ "team" ];
	if ( isDefined( wTeam ) && ( wTeam == "allies" || wTeam == "axis" ) )
		winningPlayer playLocalSound( game[ "music" ][ "winning_" + wTeam ] );

	foreach ( otherPlayer in level.players )
	{
		if ( otherPlayer == winningPlayer )
			continue;
		oTeam = otherPlayer.pers[ "team" ];
		if ( isDefined( oTeam ) && ( oTeam == "allies" || oTeam == "axis" ) )
			otherPlayer playLocalSound( game[ "music" ][ "losing_" + oTeam ] );
	}
}

playSuspenseMusicLoop()
{
	level endon( "game_ended" );
	level endon( "match_ending_soon" );

	numTracks = game[ "music" ][ "suspense" ].size;
	if ( numTracks <= 0 )
		return;

	for ( ;; )
	{
		wait( randomFloatRange( 60, 120 ) );
		playSoundOnPlayers( game[ "music" ][ "suspense" ][ randomInt( numTracks ) ] );
	}
}
