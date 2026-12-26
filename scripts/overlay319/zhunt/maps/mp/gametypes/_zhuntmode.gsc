// SPDX-License-Identifier: AGPL-3.0-or-later
init()
{
	level.isSP = false;
	level.teamBased = false;
	level.gametype = "zhunt";
	level.players = [];
	level.gameEnded = false;
	level.zhunt_travelling = false;
	level.zhunt_started = false;
	setDvar( "scr_zhunt_join_open", 0 );
	level.zhunt_stage_finished = false;
	level.zhunt_result_controls_locked = false;
	level.zhunt_cinematic = false;
	// Base health is the Lv1 value before equipment. Grow by the rank table's
	// change from Lv1, and add the carried blade in healthForRank().
	if ( getDvar( "scr_zhunt_base_health" ) == "" )
		setDvar( "scr_zhunt_base_health", 200 );
	level.zhunt_base_health = getDvarInt( "scr_zhunt_base_health" );
	// A chapter-local, configurable reconstruction default matching the
	// observed 99/99 panel. It is not an inventory count or a global PvE cap.
	if ( getDvar( "scr_zhunt_max_revives" ) == "" )
		setDvar( "scr_zhunt_max_revives", 99 );
}

start()
{
	if ( !isDefined( level.zhunt_mission_table ) )
	{
		maps\mp\gametypes\_callbacksetup::AbortLevel();
		return;
	}
	configureMapCenter();
	maps\mp\gametypes\_zhunt_hud::init();
	maps\mp\gametypes\_zhunt_entry::init();
	maps\mp\gametypes\_zhunt_parts::precache();
	maps\mp\gametypes\_zhunt_result::init();
	maps\mp\gametypes\_zhunt_mission::init();
	maps\mp\gametypes\_zhunt_flow::init();
	maps\mp\gametypes\_zhunt_enemies::init();
	maps\mp\gametypes\_zhunt_equipment::init();
	maps\mp\gametypes\_zhunt_reward::init();
	maps\mp\gametypes\_zhunt_weapons::init();
	maps\mp\gametypes\_zhunt_vehicle::init();
	maps\mp\gametypes\_zhunt_props::init();
	maps\mp\gametypes\_pve_defeat_countdown::init();
	level thread awaitPlayers();
}

configureMapCenter()
{
	// Retail playerstate tail packs objective/HUD world positions relative to
	// this center. Lower-chapter targets beyond x=-44000 cannot use zero.
	// Include zero just as the original MP spawn-bounds initialization does.
	points = [];
	if ( isDefined( level.struct ) )
		foreach ( point in level.struct )
			if ( isDefined( point.origin ) ) points[points.size] = point.origin;
	foreach ( classname in strTok( "zh_spawn_start|mp_global_intermission", "|" ) )
		foreach ( point in getEntArray( classname, "classname" ) )
			points[points.size] = point.origin;
	if ( isDefined( level.zhunt_boss_entry_target ) )
		foreach ( point in getEntArray( level.zhunt_boss_entry_target, "targetname" ) )
			points[points.size] = point.origin;
	lower = ( 0, 0, 0 );
	upper = ( 0, 0, 0 );
	foreach ( point in points )
	{
		lower = ( min( lower[0], point[0] ), min( lower[1], point[1] ), min( lower[2], point[2] ) );
		upper = ( max( upper[0], point[0] ), max( upper[1], point[1] ), max( upper[2], point[2] ) );
	}
	level.mapCenter = ( lower + upper ) * 0.5;
	setMapCenter( level.mapCenter );
	codolPrintLn( "CoDOL zhunt: map center=" + level.mapCenter );
}

awaitPlayers()
{
	expected = getDvarInt( "scr_zhunt_expected_players" );
	if ( expected < 1 || expected > 6 )
		expected = 1;
	// The clock, enemies and convoy start only after the visible entry wait.
	maps\mp\gametypes\_zhunt_entry::waitForParty( expected );
	if ( level.gameEnded )
		return;
	level.zhunt_started = true;
	setDvar( "scr_zhunt_join_open", 1 );
	foreach ( player in level.players )
		if ( isDefined( player.zhunt ) && player.sessionstate == "playing" )
			player freezeControls( false );
	level.zhunt_stage_start = getTime();
	level.zhunt_deadline = getTime() + 1800000;
	level thread matchClock();
	level thread defeatWatch();
	maps\mp\gametypes\_zhunt_enemies::start();
	maps\mp\gametypes\_zhunt_vehicle::start();
	level thread [[level.zhunt_runChapter]]();
}

matchClock()
{
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished )
	{
		if ( getTime() >= level.zhunt_deadline )
		{
			finish( false, "time_limit" );
			return;
		}
		wait( 0.25 );
	}
}

defeatWatch()
{
	clock = undefined;
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished )
	{
		alive = 0;
		foreach ( player in level.players )
		{
			if ( isDefined( player.zhunt ) && player.sessionstate == "playing" )
				alive++;
		}
		if ( alive > 0 || level.players.size == 0 )
		{
			maps\mp\gametypes\_pve_defeat_countdown::clear( clock );
			clock = undefined;
		}
		else
		{
			if ( !isDefined( clock ) )
				clock = maps\mp\gametypes\_pve_defeat_countdown::start();
			maps\mp\gametypes\_pve_defeat_countdown::tick( clock, level.players );
			if ( maps\mp\gametypes\_pve_defeat_countdown::expired( clock ) )
			{
				maps\mp\gametypes\_pve_defeat_countdown::clear( clock );
				finish( false, "team_dead" );
				return;
			}
		}
		wait( 0.1 );
	}
	maps\mp\gametypes\_pve_defeat_countdown::clear( clock );
}

award( amount, source )
{
	if ( amount <= 0 || level.gameEnded )
		return;
	foreach ( player in level.players )
	{
		if ( isDefined( player.zhunt ) )
			player maps\mp\gametypes\_zhunt_player::credit( amount, source );
	}
}

stageComplete()
{
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
		return;
	level.zhunt_stage_finished = true;
	reason = "stage_complete";
	if ( !maps\mp\gametypes\_zhunt_campaign::hasNextMap() )
		reason = "chapter_complete";
	// The calling chapter thread may end on stage_finished/game_ended.
	// Complete the receipt and result in an independent level thread.
	level thread completeStage( true, reason );
}

resultFor( player, won, reason )
{
	return player maps\mp\gametypes\_zhunt_result::buildResult( won, reason );
}

finish( won, reason )
{
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
		return;
	level.zhunt_stage_finished = true;
	level thread completeStage( won, reason );
}

lockResultControls()
{
	level.zhunt_result_controls_locked = true;
	foreach ( player in level.players )
	{
		if ( isDefined( player.zhunt ) )
		{
			player maps\mp\gametypes\_zhunt_weapons::playerStopped( "stage_complete" );
			player.zhunt.selecting_bag = false;
			player.zhunt.bag_purchase = undefined;
			player maps\mp\gametypes\_zhunt_hud::closeBossIntro();
			player closepopupMenu();
			player closeInGameMenu();
			player freezeControls( true );
		}
	}
}

completeStage( won, reason )
{
	setDvar( "scr_zhunt_join_open", 0 );
	maps\mp\gametypes\_zhunt_result::freeze();
	maps\mp\gametypes\_zhunt_vehicle::shutdown();
	maps\mp\gametypes\_zhunt_mission::cancel();
	level notify( "zhunt_stage_finished" );
	maps\mp\gametypes\_zhunt_hud::clearBossPreparation();
	maps\mp\gametypes\_zhunt_hud::clearObjectiveMarker();
	maps\mp\gametypes\_zhunt_hud::clearBoss();
	if ( !won )
		lockResultControls();
	setGameEndTime( getTime() );
	maps\mp\gametypes\_zhunt_reward::settleStage();
	if ( won && isDefined( level.zhunt_victory_dialogue ) )
		[[level.zhunt_victory_dialogue]]();
	// A slow lobby response must not turn into a successful empty reward or
	// destroy the upper-map pending events. Retry the same receipt identities.
	deadline = getTime() + 60000;
	while ( !maps\mp\gametypes\_zhunt_reward::awaitAck( 10 ) )
	{
		if ( getTime() >= deadline )
		{
			// No travel, victory or final match data with an unconfirmed
			// reward. Managed exit without a receipt fails this allocation.
			codolPrintLn( "CoDOL zhunt: stage reward timeout, aborting unconfirmed stage " + level.zhunt_stage );
			level.gameEnded = true;
			level notify( "game_ended" );
			exitLevel( false );
			return;
		}
		codolPrintLn( "CoDOL zhunt: waiting for committed stage rewards" );
	}
	foreach ( player in level.players )
		if ( isDefined( player.zhunt ) )
			player maps\mp\gametypes\_zhunt_result::setRewardEligible( player maps\mp\gametypes\_zhunt_reward::stageEligible() );
	// Players can move and fire through the helicopter call and kill medal.
	if ( won )
		lockResultControls();
	maps\mp\gametypes\_zhunt_result::publish( won, reason );
	if ( !won )
		foreach ( player in level.players )
			player maps\mp\gametypes\_zhunt_hud::showDefeat( reason );
	wait( 10 );
	maps\mp\gametypes\_zhunt_result::close();
	if ( won && maps\mp\gametypes\_zhunt_campaign::hasNextMap() )
	{
		maps\mp\gametypes\_zhunt_hud::stageVictory( maps\mp\gametypes\_zhunt_result::rankedPlayers() );
		maps\mp\gametypes\_zhunt_campaign::nextMap();
		return;
	}
	winner = "axis";
	if ( won ) winner = "allies";
	setDvar( "scr_gameended", 1 );
	codol_recordFinalOutcome( winner );
	// The final lobby list carries the already-committed crates from both
	// stages. Publish the reliable report before the map/session is released.
	deadline = getTime() + 15000;
	ready = false;
	while ( !ready )
	{
		ready = true;
		finalAttempt = getTime() >= deadline;
		foreach ( player in level.players )
			if ( isDefined( player.zhunt ) && !player.isbot )
				if ( !player maps\mp\gametypes\_zhunt_reward::publishAAR( finalAttempt ) ) ready = false;
		if ( !ready ) wait( 0.1 );
	}
	sendClientMatchData();
	deadline = getTime() + 15000;
	while ( !codolMatchResultReady() && getTime() < deadline )
		wait( 0.05 );
	if ( !codolMatchResultReady() )
		codolPrintLn( "CoDOL zhunt: final receipt timeout" );
	level.gameEnded = true;
	level notify( "game_ended" );
	exitLevel( false );
}
