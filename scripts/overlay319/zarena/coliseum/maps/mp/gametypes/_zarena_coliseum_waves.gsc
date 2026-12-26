// Zombie Arena - Coliseum (za_coliseum) official wave tables & scaling.
// Byte-exact extraction from Build 1649370 za_coliseum.ff.zone StringTables:
//   - mp/zarena_waves_recruit.csv   (10 waves, Playlist 274)
//   - mp/zarena_waves_veteran.csv   (12 waves)
//   - mp/zarena_waves_hero.csv      (15 waves, W7 miniboss)
//   - mp/zarena_waves_unlimited.csv (21 rows + W22+ endless scaling loop)
// Self-contained and island-free.
// SPDX-License-Identifier: AGPL-3.0-or-later

resolve_mode_key( round_table, difficulty )
{
	if ( isDefined( round_table ) && round_table != "" )
	{
		rt = toLower( round_table );
		if ( rt == "recruit" || rt == "veteran" || rt == "hero" || rt == "unlimited" )
			return rt;
	}
	if ( isDefined( difficulty ) )
	{
		if ( difficulty == 1 )
			return "veteran";
		if ( difficulty == 2 )
			return "hero";
		if ( difficulty >= 3 )
			return "unlimited";
	}
	return "recruit";
}

make_row( wave, c2, lanes, rate, n1, n2, elite, special, boss_tier, boss, boss_skills, intermission, gambler, hazard, category, stage )
{
	r = [];
	r[ "wave" ] = wave;
	r[ "c2" ] = c2;
	r[ "lanes" ] = lanes;
	r[ "rate" ] = rate;
	r[ "n1" ] = n1;
	r[ "n2" ] = n2;
	r[ "elite" ] = elite;
	r[ "special" ] = special;
	r[ "boss_tier" ] = boss_tier;
	r[ "boss" ] = boss;
	r[ "boss_skills" ] = boss_skills;
	r[ "intermission" ] = intermission;
	r[ "gambler" ] = gambler;
	r[ "hazard" ] = hazard;
	r[ "category" ] = category;
	r[ "stage" ] = stage;
	return r;
}

recruit_table()
{
	t = [];
	t[ 0 ] = make_row( 1,  20, 1, 0.25, 12,  7, "dog",             "",                      -1, "",               "",                   15, 1, 0, "normal",  0 );
	t[ 1 ] = make_row( 2,  20, 2, 0.25, 12,  8, "dog",             "crawler",               -1, "",               "",                   15, 1, 0, "normal",  0 );
	t[ 2 ] = make_row( 3,  30, 2, 0.25, 15,  7, "heavy",           "nova",                  -1, "",               "",                   15, 1, 0, "normal",  0 );
	t[ 3 ] = make_row( 4,  20, 4, 0.25, 16,  7, "dog heavy",       "nova sprinter",         -1, "",               "",                   15, 1, 0, "special", 0 );
	t[ 4 ] = make_row( 5,  30, 3, 0.25, 16,  8, "heavy",           "sprinter",              -1, "",               "",                   15, 1, 0, "normal",  0 );
	t[ 5 ] = make_row( 6,  20, 5, 0.10, 16,  6, "flier",           "crawler nova",          -1, "",               "",                   15, 1, 0, "normal",  0 );
	t[ 6 ] = make_row( 7,  20, 3, 0.10, 14,  6, "flier",           "crawler sprinter",      -1, "",               "",                   15, 1, 1, "normal",  0 );
	t[ 7 ] = make_row( 8,  30, 4, 0.10, 14, 10, "dog heavy",       "",                      -1, "",               "",                   15, 0, 1, "special", 0 );
	t[ 8 ] = make_row( 9,  30, 5, 0.10, 14, 10, "heavy flier dog", "crawler nova sprinter", -1, "",               "",                   15, 0, 1, "normal",  0 );
	t[ 9 ] = make_row( 10, 45, 5, 0.10, 18, 12, "heavy dog",       "crawler nova",           0, "boss_rocketman", "firestorm firebomb", 15, 0, 0, "boss",    0 );
	return t;
}

veteran_table()
{
	t = [];
	t[ 0 ]  = make_row( 1,  20, 3, 0.05, 14,  8, "dog",             "crawler",               -1, "",               "",                            15, 1, 0, "normal",  0 );
	t[ 1 ]  = make_row( 2,  30, 4, 0.10, 14,  6, "dog",             "nova",                  -1, "",               "",                            15, 1, 0, "normal",  0 );
	t[ 2 ]  = make_row( 3,  30, 5, 0.10, 15,  7, "heavy",           "nova",                  -1, "",               "",                            15, 0, 0, "normal",  0 );
	t[ 3 ]  = make_row( 4,  20, 4, 0.10, 12,  8, "dog heavy",       "sprinter nova",         -1, "",               "",                            15, 1, 0, "special", 0 );
	t[ 4 ]  = make_row( 5,  30, 6, 0.05, 15,  8, "heavy",           "sprinter",              -1, "",               "",                            15, 1, 0, "normal",  0 );
	t[ 5 ]  = make_row( 6,  20, 5, 0.10, 12,  5, "flier",           "crawler nova",          -1, "",               "",                            15, 0, 0, "normal",  0 );
	t[ 6 ]  = make_row( 7,  20, 6, 0.05, 14,  6, "heavy dog",       "crawler sprinter",      -1, "",               "",                            15, 1, 1, "normal",  0 );
	t[ 7 ]  = make_row( 8,  30, 5, 0.10, 15,  8, "heavy dog",       "",                      -1, "",               "",                            15, 1, 2, "special", 0 );
	t[ 8 ]  = make_row( 9,  30, 6, 0.05, 15, 11, "dog flier",       "crawler nova sprinter", -1, "",               "",                            15, 0, 2, "normal",  0 );
	t[ 9 ]  = make_row( 10, 45, 5, 0.10, 14, 10, "heavy dog",       "crawler nova sprinter", -1, "",               "",                            15, 1, 1, "normal",  0 );
	t[ 10 ] = make_row( 11, 30, 4, 0.05, 17, 12, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                            15, 0, 2, "normal",  0 );
	t[ 11 ] = make_row( 12, 45, 6, 0.10, 17, 14, "heavy dog flier", "crawler nova sprinter",  1, "boss_rocketman", "firestorm firebomb firewave", 15, 0, 0, "boss",    0 );
	return t;
}

hero_table()
{
	t = [];
	t[ 0 ]  = make_row( 1,  30, 5, 0.10, 15,  7, "dog",             "crawler nova",          -1, "",               "",                                      10, 0, 0, "normal",   0 );
	t[ 1 ]  = make_row( 2,  30, 6, 0.05, 15,  5, "heavy",           "crawler sprinter",      -1, "",               "",                                      10, 1, 0, "normal",   0 );
	t[ 2 ]  = make_row( 3,  45, 4, 0.05, 12, 10, "flier",           "nova sprinter",         -1, "",               "",                                      10, 0, 0, "normal",   0 );
	t[ 3 ]  = make_row( 4,  45, 5, 0.10, 12,  6, "dog heavy",       "nova sprinter",         -1, "",               "",                                      10, 1, 0, "special",  0 );
	t[ 4 ]  = make_row( 5,  45, 4, 0.10, 18,  7, "flier",           "nova sprinter",         -1, "",               "",                                      10, 1, 0, "normal",   0 );
	t[ 5 ]  = make_row( 6,  45, 5, 0.05, 18, 12, "heavy dog",       "crawler nova sprinter", -1, "",               "",                                      10, 0, 0, "normal",   0 );
	t[ 6 ]  = make_row( 7,  30, 4, 0.10,  0,  0, "dog heavy",       "sprinter",              -1, "",               "",                                      10, 1, 0, "miniboss", 0 );
	t[ 7 ]  = make_row( 8,  30, 6, 0.05, 12,  6, "dog heavy",       "",                      -1, "",               "",                                      10, 1, 1, "special",  0 );
	t[ 8 ]  = make_row( 9,  45, 4, 0.05, 18,  6, "dog flier",       "crawler nova sprinter", -1, "",               "",                                      10, 0, 1, "normal",   0 );
	t[ 9 ]  = make_row( 10, 45, 5, 0.05, 18,  7, "dog flier",       "crawler nova sprinter", -1, "",               "",                                      10, 1, 2, "normal",   0 );
	t[ 10 ] = make_row( 11, 45, 5, 0.10, 20, 13, "dog flier",       "crawler nova sprinter", -1, "",               "",                                      10, 0, 2, "normal",   0 );
	t[ 11 ] = make_row( 12, 30, 6, 0.10, 10, 10, "dog heavy",       "",                      -1, "",               "",                                      10, 1, 2, "special",  0 );
	t[ 12 ] = make_row( 13, 30, 5, 0.10, 24, 15, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 3, "normal",   0 );
	t[ 13 ] = make_row( 14, 30, 6, 0.05, 24, 14, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 3, "normal",   0 );
	t[ 14 ] = make_row( 15, 45, 6, 0.25, 10, 16, "",                "",                       2, "boss_rocketman", "firebomb firetwins firestorm firewave", 10, 0, 0, "boss",     0 );
	return t;
}

unlimited_table()
{
	t = [];
	t[ 0 ]  = make_row( 1,  30, 4, 0.05, 15,  5, "heavy",           "nova",                  -1, "",               "",                                      10, 1, 0, "normal",   0 );
	t[ 1 ]  = make_row( 2,  45, 4, 0.10, 12,  6, "dog",             "crawler",               -1, "",               "",                                      10, 1, 0, "special",  0 );
	t[ 2 ]  = make_row( 3,  45, 5, 0.10, 18,  7, "dog heavy",       "sprinter",              -1, "",               "",                                      10, 1, 0, "normal",   0 );
	t[ 3 ]  = make_row( 4,  30, 5, 0.05, 12,  6, "flier",           "",                      -1, "",               "",                                      10, 1, 1, "special",  0 );
	t[ 4 ]  = make_row( 5,  45, 6, 0.05, 18, 12, "heavy dog",       "nova",                  -1, "",               "",                                      10, 1, 2, "normal",   0 );
	t[ 5 ]  = make_row( 6,  30, 6, 0.10, 10, 10, "heavy dog",       "crawler nova",          -1, "",               "",                                      10, 1, 3, "special",  0 );
	t[ 6 ]  = make_row( 7,  45, 6, 0.05, 18,  7, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 1, 3, "normal",   0 );
	t[ 7 ]  = make_row( 8,  30, 4, 0.10,  0,  0, "dog heavy",       "sprinter",              -1, "",               "",                                      10, 1, 0, "miniboss", 1 );
	t[ 8 ]  = make_row( 9,  30, 4, 0.10, 24, 15, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 1, "normal",   1 );
	t[ 9 ]  = make_row( 10, 30, 4, 0.05, 24, 14, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 1, 1, "normal",   1 );
	t[ 10 ] = make_row( 11, 30, 5, 0.10, 24, 15, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 2, "normal",   1 );
	t[ 11 ] = make_row( 12, 30, 5, 0.05, 24, 14, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 1, 2, "normal",   1 );
	t[ 12 ] = make_row( 13, 30, 6, 0.10, 24, 15, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 3, "normal",   1 );
	t[ 13 ] = make_row( 14, 30, 6, 0.05, 24, 14, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 1, 3, "normal",   1 );
	t[ 14 ] = make_row( 15, 45, 6, 0.25, 10, 16, "",                "",                       2, "boss_rocketman", "firebomb firetwins firestorm firewave", 10, 0, 0, "boss",     1 );
	t[ 15 ] = make_row( 16, 30, 4, 0.10, 24, 15, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 1, 1, "normal",   1 );
	t[ 16 ] = make_row( 17, 30, 4, 0.05, 24, 14, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 1, "normal",   1 );
	t[ 17 ] = make_row( 18, 30, 5, 0.10, 24, 15, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 1, 2, "normal",   1 );
	t[ 18 ] = make_row( 19, 30, 5, 0.05, 24, 14, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 2, "normal",   1 );
	t[ 19 ] = make_row( 20, 30, 6, 0.10, 24, 15, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 1, 3, "normal",   1 );
	t[ 20 ] = make_row( 21, 30, 6, 0.05, 24, 14, "heavy dog flier", "crawler nova sprinter", -1, "",               "",                                      10, 0, 3, "normal",   1 );
	return t;
}

table_for_mode( mode_key )
{
	if ( mode_key == "veteran" )
		return veteran_table();
	if ( mode_key == "hero" )
		return hero_table();
	if ( mode_key == "unlimited" )
		return unlimited_table();
	return recruit_table();
}

// Backwards-compatible wrapper for legacy callers passing numeric difficulty.
table( difficulty )
{
	return table_for_mode( resolve_mode_key( "", difficulty ) );
}

is_unlimited( mode_key )
{
	return isDefined( mode_key ) && mode_key == "unlimited";
}

// Returns the authoritative row for any 1-based wave number. In Unlimited mode
// past W21, wraps cleanly over W16..W21 normal templates while inserting a
// MiniBoss every (15*k + 8) and EXO Boss every (15*k) wave, preserving the
// monotonically increasing wave number in row["wave"].
row_for_wave( tbl, mode_key, wave )
{
	if ( !isDefined( tbl ) || tbl.size < 1 )
		return undefined;
	if ( wave < 1 )
		wave = 1;
	if ( wave <= tbl.size )
		return tbl[ wave - 1 ];

	if ( !is_unlimited( mode_key ) )
		return tbl[ tbl.size - 1 ];

	// Unlimited W22+: wrap template index cleanly without mutating tbl[].
	mod15 = wave % 15;
	if ( mod15 == 0 )
		src = tbl[ 14 ];
	else if ( mod15 == 8 )
		src = tbl[ 7 ];
	else
	{
		loop_idx = 15 + ( ( wave - 16 ) % 6 );
		src = tbl[ loop_idx ];
	}

	return make_row(
		wave,
		src[ "c2" ],
		src[ "lanes" ],
		src[ "rate" ],
		src[ "n1" ],
		src[ "n2" ],
		src[ "elite" ],
		src[ "special" ],
		src[ "boss_tier" ],
		src[ "boss" ],
		src[ "boss_skills" ],
		src[ "intermission" ],
		src[ "gambler" ],
		src[ "hazard" ],
		src[ "category" ],
		1
	);
}

wave_health( wave, mode_key )
{
	// Normalize to string first so IW4 GSC never compares string vs int (unmatching_types).
	k = "recruit";
	if ( isDefined( mode_key ) )
		k = toLower( "" + mode_key );
	if ( k == "" || k == "0" || k == "recruit" )
		mult = 100;
	else if ( k == "1" || k == "veteran" )
		mult = 125;
	else if ( k == "2" || k == "hero" )
		mult = 145;
	else
		mult = 140;

	base = 150 + ( wave - 1 ) * 22;
	if ( wave > 15 )
		base = base + ( wave - 15 ) * 16;
	hp = int( base * mult / 100 );
	if ( hp > 2600 )
		hp = 2600;
	return hp;
}

wave_speed( wave, mode_key )
{
	if ( isDefined( mode_key ) && ( mode_key == "hero" || mode_key == "unlimited" ) )
	{
		if ( wave <= 1 )
			return "run";
		return "sprint";
	}
	if ( wave <= 1 )
		return "walk";
	if ( wave <= 4 )
		return "run";
	return "sprint";
}

// Retail fireball splash tiers from za_coliseum.ff.zone WeaponDefs:
//   recruit 30/15, veteran 40/20, hero 50/25 -> scaled smoothly for 100HP solo/coop.
flier_fireball_damage( mode_key )
{
	if ( isDefined( mode_key ) && ( mode_key == "hero" || mode_key == "unlimited" ) )
		return 34;
	if ( isDefined( mode_key ) && mode_key == "veteran" )
		return 26;
	return 20;
}

// Compute balanced wave add count from the CSV row + player count so solo
// players can complete all waves cleanly while 2-4p coop scales linearly.
wave_add_count( row, player_count )
{
	if ( player_count < 1 )
		player_count = 1;
	n1 = row[ "n1" ];
	n2 = row[ "n2" ];
	cat = row[ "category" ];

	if ( cat == "miniboss" )
	{
		// MiniBoss wave has its own armored champion + bounded escort wave.
		base = 8 + ( player_count - 1 ) * 3;
		if ( base > 18 )
			base = 18;
		return base;
	}

	if ( cat == "boss" )
		base = 12 + int( n2 / 3 );
	else if ( cat == "special" )
		base = n1 + int( n2 * 2 / 3 );
	else
		base = n1 + int( n2 / 2 );

	scaled = int( base * ( 100 + ( player_count - 1 ) * 25 ) / 100 );
	if ( scaled < 10 )
		scaled = 10;
	if ( scaled > 54 )
		scaled = 54;
	return scaled;
}

// Simultaneous active AI ceiling (bounded by IW4 MAX_AI = 24 and CSV n1).
wave_max_active( row, player_count )
{
	if ( player_count < 1 )
		player_count = 1;
	cap = row[ "n1" ];
	if ( !isDefined( cap ) || cap < 8 )
		cap = 10;
	// Solo stays comfortable (~12..16); 4p scales up to CSV n1 (max 20 to leave Boss/FX headroom).
	limit = int( cap * ( 75 + ( player_count - 1 ) * 10 ) / 100 );
	if ( limit < 8 )
		limit = 8;
	if ( limit > 20 )
		limit = 20;
	return limit;
}

// Maximum number of inner-circle green-ring grunt transforms allowed per wave.
wave_transform_cap( row, player_count )
{
	if ( !isDefined( row ) || row[ "category" ] == "miniboss" )
		return 0;
	if ( !isDefined( row[ "elite" ] ) || row[ "elite" ] == "" )
		return 0;
	if ( player_count < 1 )
		player_count = 1;
	w = row[ "wave" ];
	cap = 2 + int( w / 2 ) + ( player_count - 1 );
	if ( row[ "category" ] == "special" )
		cap = cap + 2;
	if ( cap > 8 )
		cap = 8;
	return cap;
}

// Builds the per-enemy species sequence for a wave strictly from the CSV row's
// `elite` (C7) and `special` (C8) columns, leaving a strong grunt proportion
// so the inner-circle Green Ring Transform mechanic has meaningful targets.
build_roster( row, total )
{
	elites = strTok( row[ "elite" ], " " );
	specials = strTok( row[ "special" ], " " );
	cat = row[ "category" ];

	roster = [];
	e_idx = 0;
	s_idx = 0;

	for ( i = 0; i < total; i++ )
	{
		pick = "grunt";
		if ( cat == "miniboss" )
		{
			if ( specials.size > 0 && ( i % 3 == 0 ) )
			{
				pick = specials[ s_idx % specials.size ];
				s_idx++;
			}
			else if ( elites.size > 0 && ( i % 3 == 1 ) )
			{
				pick = elites[ e_idx % elites.size ];
				e_idx++;
			}
		}
		else if ( cat == "special" )
		{
			if ( elites.size > 0 && ( i % 3 == 1 ) )
			{
				pick = elites[ e_idx % elites.size ];
				e_idx++;
			}
			else if ( specials.size > 0 && ( i % 3 == 2 ) )
			{
				pick = specials[ s_idx % specials.size ];
				s_idx++;
			}
		}
		else if ( cat == "boss" )
		{
			if ( elites.size > 0 && ( i % 4 == 1 ) )
			{
				pick = elites[ e_idx % elites.size ];
				e_idx++;
			}
			else if ( specials.size > 0 && ( i % 4 == 3 ) )
			{
				pick = specials[ s_idx % specials.size ];
				s_idx++;
			}
		}
		else
		{
			// Normal wave: ~16% direct elites, ~22% C8 specials, ~62% grunts
			// (grunts reaching the center green circle transform into C7 elites).
			if ( elites.size > 0 && ( i % 6 == 3 ) )
			{
				pick = elites[ e_idx % elites.size ];
				e_idx++;
			}
			else if ( specials.size > 0 && ( i % 5 == 1 ) )
			{
				pick = specials[ s_idx % specials.size ];
				s_idx++;
			}
		}
		roster[ roster.size ] = pick;
	}
	return roster;
}
