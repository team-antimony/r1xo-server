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
		  mapname == "zm_sumpf_sh" || mapname == "zm_factory_sh" );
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
	profile.rounds_source = "user_reference_16_rounds";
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
		// Solo A/B and multiplayer FH21/SH21 agree on about four minutes.
		// Apply this map/difficulty timing independently of roster-sensitive
		// balances, clocks and awards; exact initial video rosters are unknown.
		profile.charge_seconds = 240;
		profile.charge_source = "video_four_hero_maps_approx240";
	}
	if ( late_video_scope( mapname, difficulty, expected ) )
	{
		profile.holdout_seconds = 45;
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
	return profile;
}

init_rule_profile()
{
	mapname = getDvar( "mapname" );
	level.zm_rule_profile = profile_for( mapname, level.zm_difficulty, level.zm_expected_players );
	if ( !isDefined( level.zm_rule_profile ) )
		return;
	p = level.zm_rule_profile;
	codolprintln( "CoDOL zm rules: " + p.version + " " + mapname + " difficulty " +
		level.zm_difficulty + " players " + level.zm_expected_players + " holdout " +
		p.holdout_seconds + " charge " + p.charge_seconds + " portal " + p.portal_seconds +
		" initial " + p.starting_batteries + " downed_awards " + p.downed_combat_awards );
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
		return 16;
	if ( difficulty == 1 )
		return 16;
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
