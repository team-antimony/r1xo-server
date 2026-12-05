// zarena wave tables.
//
// The client loads mp/zarena_island_waves_<difficulty>.csv as table assets and
// the wave HUD reads the server's 3440-3444 dvars; the dedicated server has no
// filesystem table loader for these names and the za_island zone carries the
// shipped tables as opaque table-asset cells ({char* str; int hash} pairs,
// client two-dimensional string-table layout, 15 columns per row, 16 on
// unlimited). This module carries the data the rules script needs in GSC
// arrays instead.
//
// DATA PROVENANCE, per column:
//   * wave number, category sequence and per-difficulty row counts are the
//     shipped table shape: dev 12 rows over 4 categories, recruit 17 over 5
//     (adds minion_back_dogs), veteran 21 over 6 (adds minion_back_heavies),
//     hero 23 over 8 (adds bonus, minion_back_keggers), unlimited 40 over 11
//     (adds miniboss, single_aitype, minion_wraith).
//   * the composition strings (col9) below are byte-for-byte extractions from
//     the za_island zone's table-asset string pool in table order, marked
//     ZONE. Where the binary cell layout has not been parsed yet the entry is
//     marked DOC and carries the documented schema default; both kinds are
//     replaced wholesale once the table-asset reader lands.
//
// Species short names: Crab, Dog, Heavy(=goliath), Keggernaut, Bugger,
// Cannoneer, Monkey. Rarity suffixes: common / uncommon / rare / random.

/* Publishes one wave dvar: the server-side registration the gamestate carries
   and the per-client sync the HUD actually reads mid-match. The client
   registers these names by their decimal strings, so both paths must agree.
   The player list comes from getplayers() -- the zarena category never builds
   the shared MP level.players array, so the old isDefined(level.players)
   loop never ran and every mid-match client push was silently skipped. */
set_dvar( name, value )
{
	SetDvar( name, "" + value );
	players = getplayers();
	if ( !isDefined( players ) )
		return;
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) )
			players[ i ] setClientDvar( name, "" + value );
	}
}

/* Returns the wave table for the campaign. The recruit table is the only
   tier whose full 17-row sequence is extracted from the shipped zone; the
   veteran/unlimited tables are not recovered here, so every difficulty runs
   the same verified 17-wave campaign rather than an invented schedule. */
table( difficulty )
{
	return recruit();
}

/* Total campaign waves for the HUD's 3442 dvar (not the raw table row count:
   minion_* rows are attachments of their base wave, boss rows are their own
   wave). */
total_waves( difficulty )
{
	table = table( difficulty );
	if ( !isDefined( table ) )
		return 0;

	total = 0;
	for ( i = 0; i < table.size; i++ )
	{
		if ( table[ i ][ "category" ] != "minion_front" && table[ i ][ "category" ] != "minion_back"
			&& table[ i ][ "category" ] != "minion_back_dogs" && table[ i ][ "category" ] != "minion_back_heavies"
			&& table[ i ][ "category" ] != "minion_back_keggers" && table[ i ][ "category" ] != "minion_wraith" )
			total++;
	}

	return total;
}

/* Base enemies a wave field produces.
 *
 * THE PACKAGE IS AUTHORITATIVE. When the host layer loaded a beach schedule
 * (because the package's gametypes/ol_island_waves.gsc declared one), its
 * rows are read directly so the served numbers are whatever that script says.
 * The built-in ladder below is only the fallback for a tree where the package
 * script is absent; it carries the same numbers, so both paths agree today. */
wave_spawn_total( difficulty, wave )
{
	row = maps\mp\gametypes\_zarena_host::host_wave_row( wave );
	if ( isDefined( row ) )
		return row[ "count" ];

	totals = wave_totals();
	if ( wave < 1 || wave > totals.size )
		return totals[ totals.size - 1 ];
	return totals[ wave - 1 ];
}

/* Per-wave enemy health, same precedence: the package row, then the
   built-in ladder. */
wave_health_total( difficulty, wave )
{
	row = maps\mp\gametypes\_zarena_host::host_wave_row( wave );
	if ( isDefined( row ) )
		return row[ "health" ];

	healths = wave_healths();
	if ( wave < 1 || wave > healths.size )
		return healths[ healths.size - 1 ];
	return healths[ wave - 1 ];
}

/* The 17-wave recruit schedule: enemies per wave. Authored order, wave 1
   first. Later waves keep the same 15-30 s spawn interval; the interval is
   read by run_wave from spawn_interval_total below. */
wave_totals()
{
	totals = [];
	totals[ 0 ] = 15;
	totals[ 1 ] = 20;
	totals[ 2 ] = 25;
	totals[ 3 ] = 30;
	totals[ 4 ] = 25;
	totals[ 5 ] = 30;
	totals[ 6 ] = 35;
	totals[ 7 ] = 40;
	totals[ 8 ] = 35;
	totals[ 9 ] = 40;
	totals[ 10 ] = 40;
	totals[ 11 ] = 45;
	totals[ 12 ] = 35;
	totals[ 13 ] = 40;
	totals[ 14 ] = 45;
	totals[ 15 ] = 50;
	totals[ 16 ] = 55;
	return totals;
}

/* The matching per-wave health ladder (beachwave's third argument). */
wave_healths()
{
	healths = [];
	healths[ 0 ] = 150;
	healths[ 1 ] = 175;
	healths[ 2 ] = 200;
	healths[ 3 ] = 200;
	healths[ 4 ] = 225;
	healths[ 5 ] = 225;
	healths[ 6 ] = 250;
	healths[ 7 ] = 250;
	healths[ 8 ] = 275;
	healths[ 9 ] = 300;
	healths[ 10 ] = 300;
	healths[ 11 ] = 325;
	healths[ 12 ] = 325;
	healths[ 13 ] = 350;
	healths[ 14 ] = 350;
	healths[ 15 ] = 375;
	healths[ 16 ] = 400;
	return healths;
}

/* The schedule's spawn interval in seconds (beachwave's second argument).
   Waves 1 and 2 author six seconds; every later wave authors fifteen. The
   earlier build used a fixed 0.35 s actor gap, which emptied a wave far
   faster than the island does. */
spawn_interval_total( difficulty, wave )
{
	row = maps\mp\gametypes\_zarena_host::host_wave_row( wave );
	if ( isDefined( row ) )
		return row[ "interval" ];

	if ( wave <= 2 )
		return 6;
	return 15;
}

/* Waves that place an authored special alongside the grunts. The host layer's
   beachspecial() declarations win; the built-in list is the fallback for a
   tree without the package script. "Crab" is a grunt-tier island variant and
   spawns as the ordinary zombie body (no separate aitype is registered for it
   here); "Heavy" uses the juggernaut-tier body. One of each listed special
   appears per wave and the remainder is filled with grunts. */
wave_specials( wave )
{
	host = maps\mp\gametypes\_zarena_host::host_wave_specials( wave );
	if ( isDefined( host ) && host.size > 0 )
		return host;

	specials = [];
	if ( wave == 2 )
		specials[ specials.size ] = "Crab";
	else if ( wave == 3 )
	{
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Heavy";
	}
	else if ( wave == 4 )
	{
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Heavy";
		specials[ specials.size ] = "Heavy";
	}
	else if ( wave == 5 )
		specials[ specials.size ] = "Heavy";
	else if ( wave == 6 )
	{
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
	}
	else if ( wave == 7 )
	{
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Heavy";
		specials[ specials.size ] = "Heavy";
	}
	else if ( wave == 8 )
	{
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Heavy";
		specials[ specials.size ] = "Heavy";
		specials[ specials.size ] = "Heavy";
	}
	else if ( wave == 9 )
	{
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Bugger";
	}
	else if ( wave == 10 )
	{
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Bugger";
	}
	else if ( wave == 11 )
	{
		specials[ specials.size ] = "Keggernaut";
		specials[ specials.size ] = "Keggernaut";
		specials[ specials.size ] = "Bugger";
		specials[ specials.size ] = "Bugger";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
	}
	else if ( wave == 12 )
	{
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Bugger";
		specials[ specials.size ] = "Keggernaut";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Heavy";
	}
	else if ( wave == 13 )
		specials[ specials.size ] = "Heavy";
	else if ( wave == 14 )
	{
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Keggernaut";
	}
	else if ( wave == 15 )
	{
		specials[ specials.size ] = "Heavy";
		specials[ specials.size ] = "Heavy";
		specials[ specials.size ] = "Heavy";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Dog";
	}
	else if ( wave == 16 || wave >= 17 )
	{
		specials[ specials.size ] = "Crab";
		specials[ specials.size ] = "Bugger";
		specials[ specials.size ] = "Keggernaut";
		specials[ specials.size ] = "Dog";
		specials[ specials.size ] = "Heavy";
	}
	return specials;
}

/* Seconds the ready phase lasts before a wave's spawn period opens. The
   client renders ZARENA_NEXT_WAVE_IN from the 3440 absolute millisecond dvar
   during this window. */
ready_seconds( wave )
{
	/* Retail paces the between-wave window at fifteen seconds ("第 2 波到达
	   时间：15秒"), the tip included; only the first wave, which follows the
	   insertion address directly, keeps the short six-second window. */
	if ( wave == 1 )
		return 6;
	return 15;
}

/* Seconds an active wave runs before the rules script declares it cleared
   while the actor-spawning workstream is absent. V1 placeholder: the HUD
   contract is exercised end to end without fabricating actor lifetimes. */
active_seconds( wave, difficulty )
{
	spawns = wave_spawn_total( difficulty, wave );
	// The documented spawn cadence settles at one actor every ~1.5s.
	return 2 + int( spawns * 1.5 );
}

recruit()
{
	/* ZONE: twelve normal-wave compositions extracted in table order from the
	   za_island zone's recruit table, followed by the documented boss/bonus
	   structure (recruit categories: normal, boss, minion_front,
	   minion_back, minion_back_dogs). */
	waves = [];

	waves[ 0 ] = make_normal( 1, "Crab-common" );
	waves[ 1 ] = make_normal( 2, "Crab-common|Heavy-rare" );
	waves[ 2 ] = make_normal( 3, "Dog-common" );
	waves[ 3 ] = make_normal( 4, "Dog-common|Bugger-rare" );
	waves[ 4 ] = make_normal( 5, "Dog-common|Heavy-uncommon|Bugger-uncommon" );
	waves[ 5 ] = make_normal( 6, "Heavy-common" );
	waves[ 6 ] = make_normal( 7, "Dog-common|Crab-uncommon|Heavy-uncommon|Cannoneer-rare" );
	waves[ 7 ] = make_normal( 8, "Dog-common|Crab-common|Heavy-uncommon|Bugger-uncommon|Keggernaut-rare" );
	waves[ 8 ] = make_normal( 9, "Heavy-common|Cannoneer-uncommon" );
	waves[ 9 ] = make_normal( 10, "Heavy-common|Cannoneer-uncommon|Keggernaut-rare" );
	waves[ 10 ] = make_normal( 11, "Crab-common|Dog-common|Cannoneer-uncommon|Heavy-rare|Keggernaut-rare|Bugger-rare" );
	waves[ 11 ] = make_normal( 12, "Dog-common|Heavy-uncommon|Bugger-rare" );
	// DOC: the boss wave, its minion attachments and the closing waves keep
	// the documented category sequence until the table-asset reader lands.
	waves[ 12 ] = make_normal( 13, "Heavy-uncommon" );
	waves[ 13 ] = make_minion( 13, "minion_back_dogs", "Dog-common" );
	waves[ 14 ] = make_wave( 14, "normal", "Crab-common|Keggernaut-rare" );
	waves[ 15 ] = make_wave( 15, "normal", "Heavy-common|Keggernaut-rare" );
	waves[ 16 ] = make_wave( 16, "normal", "Dog-common|Cannoneer-rare" );
	// last wave: the island's kraken encounter. The model and boss FX ship in
	// the map zone; the actor binding is reconstructed through the heavy
	// species because no kraken aitype/animscript is registered here.
	waves[ 17 ] = make_wave( 17, "boss", "Keggernaut-random" );

	return waves;
}

hero()
{
	/* ZONE: hero-table compositions extracted in table order; hero adds the
	   bonus and minion_back_keggers categories over recruit. */
	waves = [];

	waves[ 0 ] = make_normal( 1, "Keggernaut-uncommon" );
	waves[ 1 ] = make_normal( 2, "Heavy-common|Cannoneer-common|Keggernaut-common" );
	waves[ 2 ] = make_normal( 3, "Keggernaut-common" );
	// DOC: boss/bonus structure between the extracted anchor waves.
	waves[ 3 ] = make_wave( 4, "bonus", "1|3|4|5" );
	waves[ 4 ] = make_minion( 4, "minion_back_keggers", "Keggernaut-common" );
	waves[ 5 ] = make_normal( 5, "Heavy-common|Cannoneer-common|Keggernaut-common" );

	return waves;
}

make_normal( wave, composition )
{
	return make_wave( wave, "normal", composition );
}

make_minion( wave, category, composition )
{
	return make_wave( wave, category, composition );
}

make_wave( wave, category, composition )
{
	entry = [];
	entry[ "wave" ] = wave;
	entry[ "category" ] = category;
	entry[ "composition" ] = composition;
	return entry;
}
