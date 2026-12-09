// Clean-room multiplayer announcer dialog & match music registry.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	game[ "voice" ][ "allies" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "allies" );
	game[ "voice" ][ "axis" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "axis" );

	game[ "music" ][ "spawn_allies" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "allies" ) + "spawn_music";
	game[ "music" ][ "defeat_allies" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "allies" ) + "defeat_music";
	game[ "music" ][ "victory_allies" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "allies" ) + "victory_music";
	game[ "music" ][ "winning_allies" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "allies" ) + "winning_music";
	game[ "music" ][ "losing_allies" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "allies" ) + "losing_music";

	game[ "music" ][ "spawn_axis" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "axis" ) + "spawn_music";
	game[ "music" ][ "defeat_axis" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "axis" ) + "defeat_music";
	game[ "music" ][ "victory_axis" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "axis" ) + "victory_music";
	game[ "music" ][ "winning_axis" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "axis" ) + "winning_music";
	game[ "music" ][ "losing_axis" ] = maps\mp\gametypes\_teams::getTeamVoicePrefix( "axis" ) + "losing_music";

	game[ "music" ][ "losing_time" ] = "mp_time_running_out_losing";
	game[ "music" ][ "suspense" ] = [];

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
	game[ "dialog" ][ "offense_obj" ] = "boost";
	game[ "dialog" ][ "defense_obj" ] = "boost";
	game[ "dialog" ][ "hardcore" ] = "hardcore";
	game[ "dialog" ][ "highspeed" ] = "highspeed";
	game[ "dialog" ][ "tactical" ] = "tactical";
	game[ "dialog" ][ "challenge" ] = "challengecomplete";
	game[ "dialog" ][ "promotion" ] = "promotion";
	game[ "dialog" ][ "bomb_taken" ] = "bomb_taken";
	game[ "dialog" ][ "bomb_lost" ] = "bomb_lost";
	game[ "dialog" ][ "bomb_defused" ] = "bomb_defused";
	game[ "dialog" ][ "bomb_planted" ] = "bomb_planted";
	game[ "dialog" ][ "obj_taken" ] = "securedobj";
	game[ "dialog" ][ "obj_lost" ] = "lostobj";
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
	game[ "dialog" ][ "attack" ] = "attack";
	game[ "dialog" ][ "defend" ] = "defend";
	game[ "dialog" ][ "offense" ] = "offense";
	game[ "dialog" ][ "defense" ] = "defense";
	game[ "dialog" ][ "halftime" ] = "halftime";
	game[ "dialog" ][ "overtime" ] = "overtime";
	game[ "dialog" ][ "side_switch" ] = "switching";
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
	game[ "dialog" ][ "ti_destroyed" ] = "ti_blocked";
}
