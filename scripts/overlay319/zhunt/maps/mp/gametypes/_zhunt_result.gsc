// SPDX-License-Identifier: AGPL-3.0-or-later
// Shared chapter result accounting. Retail consumes the three score components;
// their server formula is reconstructed, independently configurable and recorded.
init()
{
	if ( level.zhunt_stage == 0 || !isDefined( game["zhunt_result_history"] ) )
	{
		game["zhunt_result_history"] = spawnStruct();
		game["zhunt_result_history"].players = [];
	}
	level.zhunt_result = spawnStruct();
	level.zhunt_result.boss_id = 0;
	level.zhunt_result.boss = undefined;
	level.zhunt_result.boss_start = undefined;
	level.zhunt_result.route_ms = undefined;
	level.zhunt_result.parts = [];
	level.zhunt_result.published = false;
	level.zhunt_result.frozen = false;
	if ( getDvar( "scr_zhunt_score_damage_scope" ) == "" )
		setDvar( "scr_zhunt_score_damage_scope", "boss" );
	if ( getDvar( "scr_zhunt_score_survival_base" ) == "" )
		setDvar( "scr_zhunt_score_survival_base", 2000 );
	if ( getDvar( "scr_zhunt_score_death_penalty" ) == "" )
		setDvar( "scr_zhunt_score_death_penalty", 200 );
	if ( getDvar( "scr_zhunt_score_time_per_second" ) == "" )
		setDvar( "scr_zhunt_score_time_per_second", 10 );
}

initPlayer()
{
	self.zhunt.result_stats = spawnStruct();
	self.zhunt.result_stats.stage_damage = 0;
	self.zhunt.result_stats.boss_damage = 0;
	self.zhunt.result_stats.stage_deaths = 0;
	self.zhunt.result_stats.boss_deaths = 0;
	self.zhunt.result_stats.reward_eligible = false;
	self.zhunt.result_snapshot = undefined;
	saved = self maps\mp\gametypes\_zhunt_campaign::savedPlayer();
	if ( isDefined( saved ) && isDefined( saved.stage ) && saved.stage == level.zhunt_stage )
	{
		if ( isDefined( saved.result_stats ) )
			self.zhunt.result_stats = saved.result_stats;
		if ( isDefined( saved.result_snapshot ) )
			self.zhunt.result_snapshot = saved.result_snapshot;
	}
	self setClientDvar( "ui_playlist_difficulty", difficulty() );
}

endRoute()
{
	if ( isDefined( level.zhunt_result.route_ms ) )
		return;
	level.zhunt_result.route_ms = 0;
	if ( isDefined( level.zhunt_stage_start ) )
		level.zhunt_result.route_ms = max( 0, getTime() - level.zhunt_stage_start );
}

beginBoss( boss )
{
	if ( isDefined( level.zhunt_result.boss_start ) )
		return;
	endRoute();
	level.zhunt_result.boss = boss;
	level.zhunt_result.boss_id = int( boss.zhunt_id );
	level.zhunt_result.boss_start = getTime();
	level.zhunt_result.boss_limit_ms = 1000 * int( tableLookup( "mp/zhunt_zombie_stats.csv", 0, boss.zhunt_id, 17 ) );
	foreach ( player in level.players )
	{
		player.zhunt.result_stats.boss_damage = 0;
		player.zhunt.result_stats.boss_deaths = 0;
	}
}

recordDamage( victim, actual, hitloc )
{
	if ( actual <= 0 || level.zhunt_result.frozen )
		return;
	self.zhunt.result_stats.stage_damage += actual;
	if ( isDefined( level.zhunt_result.boss_start ) && isDefined( level.zhunt_result.boss ) && victim == level.zhunt_result.boss )
		self.zhunt.result_stats.boss_damage += actual;
}

recordDeath()
{
	if ( level.zhunt_result.frozen )
		return;
	self.zhunt.result_stats.stage_deaths++;
	if ( isDefined( level.zhunt_result.boss_start ) )
		self.zhunt.result_stats.boss_deaths++;
}

recordPart( boss, eventID )
{
	if ( level.zhunt_result.frozen || !isDefined( level.zhunt_result.boss ) || boss != level.zhunt_result.boss || eventID < 1 || eventID > 3 )
		return;
	foreach ( part in level.zhunt_result.parts )
		if ( part == eventID )
			return;
	level.zhunt_result.parts[level.zhunt_result.parts.size] = eventID;
}

setRewardEligible( eligible )
{
	self.zhunt.result_stats.reward_eligible = eligible;
	if ( isDefined( self.zhunt.result_snapshot ) )
		self.zhunt.result_snapshot.reward_eligible = eligible;
}

difficulty()
{
	if ( getDvar( "scr_zhunt_score_difficulty" ) != "" )
		return getDvarInt( "scr_zhunt_score_difficulty" );
	return getDvarInt( "g_difficulty" );
}

damageFactor()
{
	if ( getDvar( "scr_zhunt_score_damage_factor" ) != "" )
		return max( 0, getDvarFloat( "scr_zhunt_score_damage_factor" ) );
	row = 0;
	if ( difficulty() >= 2 )
		row = 1;
	// Exact authenticated table values .02/.03; assigning them to boss scoring
	// is a reconstruction, not a claim that the missing retail GSC was recovered.
	return float( tableLookupByRow( "mp/zhunt_reward_configs.csv", row, 6 ) );
}

scoreComponents( damage, deaths, elapsedMS, limitMS )
{
	value = spawnStruct();
	value.factor = damageFactor();
	value.damage = int( max( 0, damage ) * value.factor );
	value.survival = max( 0, getDvarInt( "scr_zhunt_score_survival_base" ) - deaths * getDvarInt( "scr_zhunt_score_death_penalty" ) );
	value.time = int( max( 0, limitMS - elapsedMS ) * getDvarFloat( "scr_zhunt_score_time_per_second" ) / 1000 );
	value.total = value.damage + value.survival + value.time;
	return value;
}

buildResult( won, reason )
{
	if ( isDefined( self.zhunt.result_snapshot ) )
		return self.zhunt.result_snapshot;
	freeze();
	endTime = level.zhunt_result.end_time;
	result = spawnStruct();
	result.won = won;
	result.reason = reason;
	result.chapter = level.zhunt_chapter;
	result.stage = level.zhunt_stage + 1;
	result.final = !maps\mp\gametypes\_zhunt_campaign::hasNextMap();
	result.boss_id = level.zhunt_result.boss_id;
	result.difficulty = difficulty();
	result.elapsed = int( level.zhunt_result.route_ms / 1000 );
	result.wall_elapsed = 0;
	if ( isDefined( level.zhunt_stage_start ) )
		result.wall_elapsed = int( max( 0, endTime - level.zhunt_stage_start ) / 1000 );
	result.combat_ms = 0;
	limitMS = 0;
	if ( isDefined( level.zhunt_result.boss_start ) )
	{
		result.combat_ms = max( 0, endTime - level.zhunt_result.boss_start );
		limitMS = level.zhunt_result.boss_limit_ms;
	}
	result.combat_time = int( result.combat_ms / 1000 );
	result.kills = self.kills;
	result.stage_deaths = self.zhunt.result_stats.stage_deaths;
	result.deaths = self.zhunt.result_stats.boss_deaths;
	result.boss_damage = self.zhunt.result_stats.boss_damage;
	result.stage_damage = self.zhunt.result_stats.stage_damage;
	result.damage = result.stage_damage;
	result.cash = self.zhunt.cash;
	result.damage_scope = getDvar( "scr_zhunt_score_damage_scope" );
	scoreDamage = result.boss_damage;
	if ( result.damage_scope == "stage" )
		scoreDamage = result.stage_damage;
	components = scoreComponents( scoreDamage, result.deaths, result.combat_ms, limitMS );
	// A route failure has no Boss fight to score. Preserve the real route
	// counters, but do not award a survival bonus for a fight never entered.
	if ( result.boss_id == 0 )
	{
		components.damage = 0;
		components.survival = 0;
		components.time = 0;
		components.total = 0;
	}
	result.damage_factor = components.factor;
	result.damage_score = components.damage;
	result.survival_score = components.survival;
	result.time_score = components.time;
	result.score = components.total;
	result.reward_eligible = self.zhunt.result_stats.reward_eligible;
	result.parts = level.zhunt_result.parts;
	self.zhunt.result_snapshot = result;
	return result;
}

freeze()
{
	if ( level.zhunt_result.frozen )
		return;
	endRoute();
	level.zhunt_result.end_time = getTime();
	level.zhunt_result.frozen = true;
}

publish( won, reason )
{
	if ( level.zhunt_result.published )
		return false;
	// Freeze every player's statistics before publishing. The original parser
	// sorts by damage itself; never send nicknames or pre-rounded percentages.
	ranking = "";
	count = 0;
	totalDamage = 0;
	foreach ( player in level.players )
	{
		result = player buildResult( won, reason );
		if ( count >= 6 )
			continue;
		if ( count > 0 )
			ranking += "|";
		eligible = 0;
		if ( result.reward_eligible )
			eligible = 1;
		ranking += "" + player getEntityNumber() + "|" + int( result.boss_damage ) + "|" + eligible;
		totalDamage += result.boss_damage;
		count++;
	}
	// Retail percentage arithmetic divides by the real sum. With no player
	// damage there are no ranked contributors, so omit rows rather than fake HP.
	if ( totalDamage <= 0 )
		ranking = "";
	level.zhunt_result.published = true;
	foreach ( player in level.players )
	{
		result = player.zhunt.result_snapshot;
		result.ranking = ranking;
		player archiveResult( result );
		// This retail movie specifically says 'boss defeated'. Failure remains
		// in the mode's original end-of-match presentation, not this win panel.
		if ( won && result.boss_id > 0 )
			player thread maps\mp\gametypes\_zhunt_hud::showResult( result );
	}
	return won && level.zhunt_result.boss_id > 0;
}

archiveResult( result )
{
	key = self maps\mp\gametypes\_zhunt_campaign::playerKey();
	if ( !isDefined( game["zhunt_result_history"].players[key] ) )
	{
		game["zhunt_result_history"].players[key] = spawnStruct();
		game["zhunt_result_history"].players[key].stages = [];
	}
	// No live entity references: native map(next,true) persists these structs.
	game["zhunt_result_history"].players[key].stages[level.zhunt_stage] = result;
	// Session score feeds the original match report/AAR. Recompute from the
	// stage ledger so retries and map persistence cannot add a stage twice.
	total = 0;
	foreach ( stageResult in game["zhunt_result_history"].players[key].stages )
		total += stageResult.score;
	self.score = int( total );
}

close()
{
	foreach ( player in level.players )
		player maps\mp\gametypes\_zhunt_hud::closeResult();
}

rankedPlayers()
{
	ranked = [];
	foreach ( player in level.players )
	{
		if ( !isDefined( player.zhunt ) || !isDefined( player.zhunt.result_snapshot ) ) continue;
		score = player.zhunt.result_snapshot.boss_damage;
		rank = 0;
		foreach ( other in level.players )
		{
			if ( !isDefined( other.zhunt ) || !isDefined( other.zhunt.result_snapshot ) ) continue;
			damage = other.zhunt.result_snapshot.boss_damage;
			if ( damage > score || ( damage == score && other getEntityNumber() < player getEntityNumber() ) ) rank++;
		}
		ranked[rank] = player;
	}
	return ranked;
}
