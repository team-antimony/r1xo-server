// Pure rules shared by the round controller and its executable contract tests.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Source evidence and reconstruction boundaries:
// docs/PVE-僵尸围城核心脚本实现记录.md (2026-10-19).

difficulty_column( difficulty )
{
	if ( difficulty < 0 || difficulty > 3 )
		return 0;
	return difficulty + 1;
}

// Original two-solo-video scope. This is NOT a gate for all release rules.
// Starting energy, downed awards and clocks retain their own narrow evidence.
late_video_scope( mapname, difficulty, expected )
{
	return difficulty == 2 && expected == 1 &&
		( mapname == "zm_prototype_sh" || mapname == "zm_asylum_sh" );
}

release_scope( mapname, difficulty, expected )
{
	return ( difficulty == 0 || difficulty == 2 ) && expected >= 1 && expected <= 4 &&
		( mapname == "zm_prototype_sh" || mapname == "zm_asylum_sh" ||
		  mapname == "zm_sumpf_sh" || mapname == "zm_factory_sh" ||
		  mapname == "zm_theater_sh" );
}

// Per-field evidence and compatibility, not a claim that all 32 combinations
// were observed in retail. docs/僵尸围城六类功能全地图实施-20261027.md.
profile_for( mapname, difficulty, expected )
{
	if ( !release_scope( mapname, difficulty, expected ) )
		return undefined;
	profile = spawnStruct();
	profile.version = "field_scopes_20261027";
	profile.rounds = historical_round_limit( difficulty );
	profile.rounds_source = "video_8_normal_16_hero";
	profile.holdout_seconds = 0;
	profile.holdout_source = "compat_pending_final_trigger";
	profile.charge_seconds = 180;
	profile.charge_source = "compat_pending_normal_wait";
	// Paired opening/closing observations now support about one minute on
	// every map, including ordinary Asylum/Sumpf/Factory added on 2026-10-27.
	profile.portal_seconds = 60;
	profile.portal_source = "video_four_maps_normal_hero_approx60";
	profile.final_heavy_first_seconds = 15;
	profile.final_heavy_interval_seconds = 60;
	profile.starting_batteries = 0;
	profile.starting_source = "compat_pending_first_spawn";
	profile.downed_combat_awards = false;
	profile.downed_source = "compat_pending_downed_events";
	profile.bleedout_seconds = 45;
	profile.bleedout_source = "compat_pending_bleedout";
	profile.solo_end_display_seconds = 0;
	profile.warning_source = "compat_no_separate_warning";
	if ( difficulty == 2 )
	{
		profile.holdout_seconds = 45;
		profile.holdout_source = "configured_hero_holdout";
		// Solo A/B and multiplayer FH21/SH21 agree on about four minutes.
		// Apply this map/difficulty timing independently of roster-sensitive
		// balances, clocks and awards; exact initial video rosters are unknown.
		profile.charge_seconds = 240;
		profile.charge_source = "video_four_hero_maps_approx240";
	}
	if ( late_video_scope( mapname, difficulty, expected ) )
	{
		profile.holdout_source = "video_AB_duration_not_trigger";
		profile.starting_batteries = 1;
		profile.starting_source = "video_AB_initial_one";
		profile.downed_combat_awards = true;
		profile.downed_source = "video_B_shared_two_solo_heroes";
		if ( mapname == "zm_prototype_sh" )
		{
			profile.bleedout_seconds = 40;
			profile.bleedout_source = "video_B_solo_hero_40";
			profile.solo_end_display_seconds = 30;
			profile.warning_source = "video_B_display_only_30";
		}
	}
	configure_wave_schedule( profile, mapname, difficulty );
	return profile;
}

// Numbered wave budgets include any heavy. Dog waves are separate and keyed
// by the preceding numbered wave. The budgets do not scale with the roster.
configure_wave_schedule( profile, mapname, difficulty )
{
	if ( mapname == "zm_theater_sh" )
	{
		profile.dog_health = [];
		profile.dog_health[ profile.rounds ] = 135;
		if ( difficulty == 2 )
			profile.dog_health[ profile.rounds ] = 393;
		return;
	}

	prototype = mapname == "zm_prototype_sh";
	if ( difficulty == 2 )
	{
		if ( prototype )
			counts = "16 19 21 27 28 31 34 34 35 34 35 36 37 38 39 40";
		else
			counts = "21 27 22 36 42 42 53 50 42 56 60 64 68 73 77 80";
	}
	else if ( prototype )
		counts = "15 18 20 26 27 29 32 32";
	else
		counts = "20 26 21 34 40 40 50 47";

	counts = strTok( counts, " " );
	profile.wave_budgets = [];
	for ( i = 0; i < counts.size; i++ )
		profile.wave_budgets[ i + 1 ] = int( counts[ i ] );

	profile.dog_budgets = [];
	profile.dog_budgets[ 5 ] = 6;
	if ( !prototype )
	{
		// Dog waves and extraction share one health table on Asylum, Sumpf and Factory.
		profile.dog_health = [];
		if ( difficulty == 2 )
		{
			profile.dog_health[ 5 ] = 135;
			profile.dog_health[ 9 ] = 238;
			profile.dog_health[ 13 ] = 341;
			profile.dog_health[ profile.rounds ] = 393;
		}
		else
		{
			profile.dog_health[ 5 ] = 99;
			profile.dog_health[ profile.rounds ] = 135;
		}
	}
	profile.heavy_after_kills = [];
	if ( difficulty != 2 )
		return;
	profile.dog_budgets[ 9 ] = 6;
	profile.dog_budgets[ 13 ] = 8;
	if ( prototype )
		return;
	profile.heavy_after_kills[ 4 ] = 15;
	profile.heavy_after_kills[ 7 ] = 6;
	profile.heavy_after_kills[ 9 ] = 0;
	profile.heavy_after_kills[ 10 ] = 34;
	profile.heavy_after_kills[ 12 ] = 37;
	profile.heavy_after_kills[ 13 ] = 65;
	profile.heavy_after_kills[ 14 ] = 70;
	profile.heavy_after_kills[ 15 ] = 75;
}

init_rule_profile()
{
	mapname = getDvar( "mapname" );
	level.zm_rule_profile = profile_for( mapname, level.zm_difficulty, level.zm_expected_players );
	level.zm_theater_waves = mapname == "zm_theater_sh" && isDefined( level.zm_rule_profile );
	if ( level.zm_theater_waves )
	{
		level.zm_theater_dog_rounds = [];
		if ( level.zm_difficulty == 2 )
		{
			first = 5 + randomInt( 2 );
			level.zm_theater_dog_rounds[ first ] = true;
			level.zm_theater_dog_rounds[ first + 4 + randomInt( 2 ) ] = true;
		}
	}
	if ( !isDefined( level.zm_rule_profile ) )
		return;
	p = level.zm_rule_profile;
	codolprintln( "CoDOL zm rules: " + p.version + " " + mapname + " difficulty " +
		level.zm_difficulty + " players " + level.zm_expected_players + " holdout " +
		p.holdout_seconds + " charge " + p.charge_seconds + " portal " + p.portal_seconds +
		" initial " + p.starting_batteries + " downed_awards " + p.downed_combat_awards );
}

theater_wave_budget( wave, humans, late_budget )
{
	if ( wave >= 10 )
		return int( late_budget * 1.75 + 0.5 );

	teamsize = humans + 3;
	if ( wave < 6 )
		return teamsize * ( 4 + wave );
	return 10 * teamsize + ( wave - 5 ) * ( humans - 1 ) * 2;
}

theater_spawn_wait( wave )
{
	// The engine advances one network frame after each wait at 20 Hz.
	if ( wave < 6 )
		return 0.35;
	if ( wave < 10 )
		return 1.55;
	return max( 0.95, 1.25 - ( wave - 10 ) * 0.04 );
}

// Raw CS+0x40 / CI+0xa4 units, not icon count or displayed percentage.
// The four shipped map scales use the same denomination as retail4665EC.
battery_energy_unit()
{
	return int( 1000 * level.zombie_vars[ "battery_multiplier" ] );
}

battery_energy_capacity()
{
	// PLATFORM_DYK_ZM_MSG8 limits energy to five batteries. Retail 466727
	// draws at most four icons; 4667FB/466854 shows 100% at five units.
	// This HUD capacity applies to every map, difficulty and player count.
	return 5 * battery_energy_unit();
}

// Historical 2014/2015 survival schedule, NOT a measured build164 constant.
// Maps can replace this through endgame::configure after recovering their rules.
// Column VETERAN (debug tuning) has no evidenced finite schedule.
historical_round_limit( difficulty )
{
	if ( difficulty == 0 )
		return 8;
	if ( difficulty == 1 )
		return 12;
	if ( difficulty == 2 )
		return 16;
	return 0;
}

roster_ready( expected, connected, spawned )
{
	return expected >= 1 && expected <= 4 && connected == expected && spawned == expected;
}

round_complete( ready, finished, budget, spawned, remaining, alive )
{
	return ready && finished && budget > 0 && spawned == budget && remaining == 0 && alive == 0;
}

valid_final_config( rounds, holdout, charge, window, exits, required, expected )
{
	return rounds >= 1 && rounds <= 1000 && holdout >= 0 && holdout <= 3600 &&
		charge >= 0 && charge <= 3600 && window > 0 && window <= 600 && exits > 0 &&
		required >= 1 && required <= expected && expected >= 1 && expected <= 4;
}

spawn_delay_after_round( delay )
{
	delay = delay * 0.95;
	if ( delay < 0.08 )
		return 0.08;
	return delay;
}
