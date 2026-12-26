// survival -- clean-room Spec Ops survival rules.  SPDX-License-Identifier: AGPL-3.0-or-later
//
// EVIDENCE (measured out of the retail zones with tools/probe_zone319; nothing
// here is copied from another project):
//
//  * coop_survival_mp_firingrange.ff carries mp/survival_waves_firingrange.csv,
//    20 rows x 10 columns.  Column 2 is the wave number 1..20, column 3 the
//    difficulty tier a wave pins (easy/regular/hardened/elite/veteran), column
//    5 the enemy tokens, column 4 (or, when empty, column 6) their counts in
//    the same order, column 7 juggernaut targets, column 8 aerial support.
//  * The same zone's addon_map_ents places ONE actor template per enemy class
//    (actor_enemy_so_easy .. actor_enemy_so_veteran, actor_enemy_so_armored/
//    chemical/martyrdom/riotshield/rpg/sniper/claymore/demolitionist/noob,
//    actor_enemy_dog_so, actor_enemy_dog_so_martyrdom, actor_enemy_wolf_so,
//    actor_enemy_wolf_so_martyrdom, actor_enemy_juggernaut_so_survival/
//    explosive/riotshield/bfg), spawnflags 5 (7 for juggernauts, which also
//    carry targetname jug_regular / jug_explosive / jug_riotshield /
//    jug_minigun and count 999), plus 9 info_player_start_so.
//  * Those templates are ET_ACTOR_SPAWNER entities: <ent> spawnactor() in
//    src/codol/player/codol_actor_spawn.cpp duplicates the spawner's fields
//    and places the actor at the spawner's current origin, which is the only
//    way this server can raise an AI actor.
//
// The rules here therefore move a template to a spawn point and call
// spawnactor() on it once per enemy.  Spawn points are the map's own
// info_player_start_so (the only general-purpose points the session zone
// authors); a point is never used while a player stands on it.
//
// AERIAL SUPPORT (column 8) is read and logged but not spawned: the zone's
// choppers are script_vehicle entities (targetname chopper / missile_chopper),
// and the server has no vehicle path driver for them yet.  This is the one
// wave feature the port leaves out, and it says so in the log rather than
// pretending a chopper arrived.

init()
{
	level.survival = true;
	level.survival_wave = 0;
	level.survival_waves = 20;
	level.survival_enemies = [];
	level.survival_intermission = 12;
	level.survival_spawn_templates = [];
	level.survival_non_spawners = 0;
	level.survival_aerial_pending = 0;
}

// The session zone travels on codol_sessionMap; only coop_survival_* missions
// run these rules.  The level script calls this before the gametype script, so
// it must not depend on anything _coopmode::init sets.
isSession()
{
	session = getDvar( "codol_sessionMap" );
	return isDefined( session ) && strStartsWith( session, "coop_survival" );
}

// Wave table name: mp/survival_waves_<level without "mp_">.csv, which is how
// coop_survival_mp_firingrange.ff names its own table for level mp_firingrange.
waveTable()
{
	mapnameValue = getDvar( "mapname" );
	base = mapnameValue;
	/* getSubStr( string, start, END ) -- the third argument is the end index,
	 * not a length (measured: passing size-3 produced "firingra"). */
	if ( strStartsWith( mapnameValue, "mp_" ) )
		base = getSubStr( mapnameValue, 3, mapnameValue.size );

	return "mp/survival_waves_" + base + ".csv";
}

classForToken( token )
{
	/* The survival gametype zone carries mp/survival_ai_types.csv; column 0 is
	 * the wave token, column 3 the actor classname (MEASURED: easy ->
	 * actor_enemy_so_easy, jug_regular -> actor_enemy_juggernaut_so_survival,
	 * dog_reg -> actor_enemy_dog_so, ...). Prefer the shipped table; the
	 * hard-coded fallbacks below cover tokens the table does not name. */
	fromTable = tableLookup( "mp/survival_ai_types.csv", 0, token, 3 );
	if ( fromTable != "" && strStartsWith( fromTable, "actor_" ) )
		return fromTable;

	if ( token == "dog_reg" )		return "actor_enemy_dog_so";
	if ( token == "dog_splode" )		return "actor_enemy_dog_so_martyrdom";
	if ( token == "wolf_reg" )		return "actor_enemy_wolf_so";
	if ( token == "wolf_splode" )		return "actor_enemy_wolf_so_martyrdom";
	if ( token == "armored" )		return "actor_enemy_so_armored";
	if ( token == "chemical" )		return "actor_enemy_so_chemical";
	if ( token == "martyrdom" )		return "actor_enemy_so_martyrdom";
	if ( token == "riotshield" )		return "actor_enemy_so_riotshield";
	if ( token == "rpg" )			return "actor_enemy_so_rpg";
	if ( token == "sniper" )		return "actor_enemy_so_sniper";
	if ( token == "claymore" )		return "actor_enemy_so_claymore";
	if ( token == "demolitionist" )		return "actor_enemy_so_demolitionist";
	if ( token == "noob" )			return "actor_enemy_so_noob";
	if ( token == "easy" )			return "actor_enemy_so_easy";
	if ( token == "regular" )		return "actor_enemy_so_regular";
	if ( token == "hardened" )		return "actor_enemy_so_hardened";
	if ( token == "elite" )			return "actor_enemy_so_elite";
	if ( token == "veteran" )		return "actor_enemy_so_veteran";
	if ( token == "jug_regular" )		return "actor_enemy_juggernaut_so_survival";
	if ( token == "jug_explosive" )		return "actor_enemy_juggernaut_explosive";
	if ( token == "jug_riotshield" )	return "actor_enemy_juggernaut_riotshield";
	if ( token == "jug_minigun" )		return "actor_enemy_juggernaut_bfg";

	return undefined;
}

// The shipped 3.19 survival aitypes call this contract (aitype/enemy_so_*.gsc
// main()/precache()); the imported script tree has them, so the functions must
// exist here or every one of those aitypes fails to link:
//
//   main()     -> _survival::setupActor( <ai_types token>, <body model> )
//                 self attach( <head alias>, "", true )
//   precache() -> _survival::precacheActor( <ai_types token>, <body model> )
//
// The token is column 0 of mp/survival_ai_types.csv, which the mounted
// common_gametype_survival zone ships (MEASURED 2026-12-05: easy/regular/...
// rows map the token to actor_enemy_so_*, a weapon, health, speed, accuracy and
// score). The engagement bands are the coop soldier's default branch; the
// animtree declaration is what registers the server's generic_human tree (the
// species row binds selector 0 / animlists/common_human).
setupActor( type, body )
{
	self.animTree = "generic_human.atr";
	self.team = "axis";
	self.type = "soldier";
	self.csvInclude = "";

	health = tableLookup( "mp/survival_ai_types.csv", 0, type, 6 );
	speed = tableLookup( "mp/survival_ai_types.csv", 0, type, 7 );
	accuracy = tableLookup( "mp/survival_ai_types.csv", 0, type, 9 );

	if ( isDefined( health ) && health != "" )
		self.health = int( health );
	else
		self.health = 100;
	if ( isDefined( accuracy ) && accuracy != "" )
		self.accuracy = float( accuracy );
	else
		self.accuracy = 1;
	if ( isDefined( speed ) && speed != "" )
		self.survival_speed = float( speed );

	// The dog and wolf variants share the dog species: their aitypes call this
	// same contract with dog_reg / dog_splode / wolf_reg / wolf_splode and the
	// model they want. animlists/common_dog (bit 0x02) is the coop dog's
	// binding; the coop dog state machine owns the rest.
	if ( type == "dog_reg" || type == "dog_splode" || type == "wolf_reg" || type == "wolf_splode" )
	{
		self.animTree = "dog.atr";
		self.team = "axis";
		self.type = "dog";
		self.voice = "american";
		self.skeleton = "base";
		if ( isDefined( body ) && body != "" && codol_isModelMounted( body ) )
			self setModel( body );
		else
			self character\character_so_dog::main();
		self setEngagementMinDist( 0, 0 );
		self setEngagementMaxDist( 100, 300 );
		self.meleeattackdist = 100;
		return;
	}

	if ( isDefined( body ) && body != "" && codol_isModelMounted( body ) )
	{
		self setModel( body );
		if ( type != "demolitionist" && type != "emp" && type != "scrambler" &&
		     type != "claymore" && type != "noob" && type != "rpg" )
			self character\character_so_survival::attachGear( type );
	}
	else
		self character\character_so_survival::main( type );

	self attachSurvivalWeapon( type );
	self setEngagementMinDist( 128, 0 );
	self setEngagementMaxDist( 1200, 1600 );
	self.meleeattackdist = 1400;
}

attachSurvivalWeapon( type )
{
	wmodel = survivalWeaponModel( type );
	if ( !isDefined( wmodel ) || wmodel == "" || wmodel == "tag_origin" )
		return;
	if ( !isDefined( level.survival_weapon_models ) || !isDefined( level.survival_weapon_models[ wmodel ] ) )
		return;
	self attach( wmodel, "tag_weapon_right", true );
	self.survival_weapon_model = wmodel;
}

survivalWeaponModel( type )
{
	// Column 4 of mp/survival_ai_types.csv is the primary weapon (col 5 is grenade).
	fromTable = tableLookup( "mp/survival_ai_types.csv", 0, type, 4 );
	if ( isDefined( fromTable ) && fromTable != "" && fromTable != "none" )
	{
		parts = strTok( fromTable, "|" );
		if ( parts.size > 0 && codol_isWeaponMounted( parts[ 0 ] ) )
		{
			model = getWeaponModel( parts[ 0 ] );
			if ( isDefined( model ) && model != "" && model != "tag_origin" && codol_isModelMounted( model ) )
				return model;
		}
	}

	models = survivalWeaponCandidates( type );
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[ i ] ) )
			return models[ i ];
	}
	return undefined;
}

survivalWeaponCandidates( type )
{
	// Verified from retail 3.19 common_mp.ff (ncs_mdl_common_mp) via probe_zone319:
	// 3.19 rifles/SMGs are modular composed ("*") weapons with no standalone XModel;
	// these are the real mounted weapon props in ncs_mdl_common_mp.
	m = [];
	if ( type == "riotshield" || type == "jug_riotshield" )
		m[ m.size ] = "weapon_riot_shield_mp";
	else if ( type == "rpg" )
		m[ m.size ] = "wea_rpg_rpg_blk_stow";
	else if ( type == "demolitionist" )
		m[ m.size ] = "wea_at4_at4_blk_stow";
	m[ m.size ] = "wea_mg4ss_prop";
	m[ m.size ] = "wea_rpg_rpg_blk_stow";
	m[ m.size ] = "wea_at4_at4_blk_stow";
	m[ m.size ] = "weapon_riot_shield_mp";
	return m;
}

precacheActor( type, body )
{
	if ( isDefined( body ) && body != "" && codol_isModelMounted( body ) )
		precacheModel( body );
	if ( type == "dog_reg" || type == "dog_splode" || type == "wolf_reg" || type == "wolf_splode" )
		character\character_so_dog::precache();
	else
	{
		character\character_so_survival::precache( type );
		if ( !isDefined( level.survival_weapon_models ) )
			level.survival_weapon_models = [];
		wmodel = survivalWeaponModel( type );
		if ( isDefined( wmodel ) && !isDefined( level.survival_weapon_models[ wmodel ] ) )
		{
			precacheModel( wmodel );
			level.survival_weapon_models[ wmodel ] = true;
		}
	}
}

// The map authors exactly one template per class; a class missing from the
// mounted zone simply does not spawn (and says so once per wave).
templateFor( classname )
{
	for ( i = 0; i < level.survival_spawn_templates.size; i++ )
		if ( level.survival_spawn_templates[ i ].classname == classname )
			return level.survival_spawn_templates[ i ];

	/* getEnt errors when the classname has more than one entity ("getent used
	 * with more than one entity"); the arrays the session zone authors can hold
	 * duplicates, so take the first match from getEntArray. */
	list = getEntArray( classname, "classname" );
	if ( !isDefined( list ) || list.size == 0 )
		return undefined;

	template = list[ 0 ];
	level.survival_spawn_templates[ level.survival_spawn_templates.size ] = template;
	return template;
}

// One template per class.  The classes are the ones the session zone's
// addon_map_ents authors; collectTemplate() is called once per class because
// this GSC compiler has no inline array literal (measured 2026-12-02: a
// literal is a "bad syntax" compile error).
collectTemplate( classname )
{
	list = getEntArray( classname, "classname" );
	if ( !isDefined( list ) || list.size == 0 )
		return 0;
	template = list[ 0 ];

	/* The mapents actor entries only spawn through the actor-spawner path; an
	 * entity the engine loaded as a plain general entity cannot duplicate an
	 * actor, so it is not registered (and the count says why). */
	if ( !template isActorSpawner() )
	{
		level.survival_non_spawners = level.survival_non_spawners + 1;
		return 0;
	}

	// Every template in the mapents is on the axis team's side.
	template setSpawnerTeam( "axis" );
	level.survival_spawn_templates[ level.survival_spawn_templates.size ] = template;
	return 1;
}

collectSpawnTemplates()
{
	found = 0;
	found = found + collectTemplate( "actor_enemy_so_easy" );
	found = found + collectTemplate( "actor_enemy_so_regular" );
	found = found + collectTemplate( "actor_enemy_so_hardened" );
	found = found + collectTemplate( "actor_enemy_so_elite" );
	found = found + collectTemplate( "actor_enemy_so_veteran" );
	found = found + collectTemplate( "actor_enemy_so_armored" );
	found = found + collectTemplate( "actor_enemy_so_chemical" );
	found = found + collectTemplate( "actor_enemy_so_martyrdom" );
	found = found + collectTemplate( "actor_enemy_so_riotshield" );
	found = found + collectTemplate( "actor_enemy_so_rpg" );
	found = found + collectTemplate( "actor_enemy_so_sniper" );
	found = found + collectTemplate( "actor_enemy_so_claymore" );
	found = found + collectTemplate( "actor_enemy_so_demolitionist" );
	found = found + collectTemplate( "actor_enemy_so_noob" );
	found = found + collectTemplate( "actor_enemy_dog_so" );
	found = found + collectTemplate( "actor_enemy_dog_so_martyrdom" );
	found = found + collectTemplate( "actor_enemy_wolf_so" );
	found = found + collectTemplate( "actor_enemy_wolf_so_martyrdom" );
	found = found + collectTemplate( "actor_enemy_juggernaut_so_survival" );
	found = found + collectTemplate( "actor_enemy_juggernaut_explosive" );
	found = found + collectTemplate( "actor_enemy_juggernaut_riotshield" );
	found = found + collectTemplate( "actor_enemy_juggernaut_bfg" );

	codolprintln( "CoDOL survival: " + found + " actor spawner templates in the session zone" );
	if ( level.survival_non_spawners > 0 )
		codolprintln( "CoDOL survival: " + level.survival_non_spawners + " authored actor entities are not spawners (engine conversion missing)" );

	level.survival_spawn_points = getEntArray( "info_player_start_so", "classname" );
	codolprintln( "CoDOL survival: " + level.survival_spawn_points.size + " spawn points" );
}

// Never drop an enemy on top of a player: a point within 450 units of any live
// player is passed over; if every point is close, pick the farthest point.
pointIsClear( point )
{
	if ( !isDefined( level.players ) )
		return true;
	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];
		if ( !isDefined( player ) || !isAlive( player ) )
			continue;
		if ( isDefined( player.sessionstate ) && player.sessionstate != "playing" )
			continue;
		if ( distance( player.origin, point.origin ) < 450 )
			return false;
	}
	return true;
}

pickSpawnPoint()
{
	if ( level.survival_spawn_points.size == 0 )
		return undefined;

	start = randomInt( level.survival_spawn_points.size );
	for ( i = 0; i < level.survival_spawn_points.size; i++ )
	{
		point = level.survival_spawn_points[ ( start + i ) % level.survival_spawn_points.size ];
		if ( pointIsClear( point ) )
			return point;
	}

	best = level.survival_spawn_points[ start ];
	bestDistSq = -1;
	for ( i = 0; i < level.survival_spawn_points.size; i++ )
	{
		point = level.survival_spawn_points[ i ];
		nearest = survivalClosestPlayer( point.origin );
		if ( !isDefined( nearest ) )
			return point;
		d = distanceSquared( point.origin, nearest.origin );
		if ( d > bestDistSq )
		{
			bestDistSq = d;
			best = point;
		}
	}
	return best;
}

spawnEnemy( classname, difficulty )
{
	template = templateFor( classname );
	if ( !isDefined( template ) )
	{
		codolprintln( "CoDOL survival: no template for " + classname );
		return undefined;
	}

	point = pickSpawnPoint();
	if ( !isDefined( point ) )
	{
		codolprintln( "CoDOL survival: no spawn point for " + classname );
		return undefined;
	}

	// Move the template, then duplicate it: spawnactor() places the actor at
	// the spawner's current origin (codol_actor_spawn.cpp ActorSpawn).
	// setOrigin is registered as a player command in this engine; assigning the
	// field moves any entity and updates its link (used by _explosive_barrels,
	// _utility and the gameobject helpers).
	template.origin = point.origin;
	template.count = 999;

	enemy = template spawnActor( 0 );
	if ( !isDefined( enemy ) )
	{
		codolprintln( "CoDOL survival: spawnactor failed for " + classname );
		return undefined;
	}

	enemy.difficulty = difficulty;
	enemy.goalradius = 96;
	enemy thread survivalEnemyThink();
	level.survival_enemies[ level.survival_enemies.size ] = enemy;
	return enemy;
}

survivalClosestPlayer( origin )
{
	best = undefined;
	bestDistSq = 999999999;
	if ( !isDefined( level.players ) )
		return undefined;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( !isDefined( p ) || !isAlive( p ) )
			continue;
		if ( isDefined( p.sessionstate ) && p.sessionstate != "playing" )
			continue;
		d = distanceSquared( origin, p.origin );
		if ( d < bestDistSq )
		{
			bestDistSq = d;
			best = p;
		}
	}
	return best;
}

survivalEnemyThink()
{
	self endon( "death" );
	level endon( "game_ended" );

	self.goalradius = 96;
	for ( ;; )
	{
		target = survivalClosestPlayer( self.origin );
		if ( isDefined( target ) )
		{
			self setGoalPos( target.origin );
			if ( distanceSquared( self.origin, target.origin ) <= 6400 )
			{
				if ( isAlive( target ) && ( !isDefined( target.sessionstate ) || target.sessionstate == "playing" ) )
					target doDamage( 25, self.origin, self, self );
				wait( 1.0 );
				continue;
			}
		}
		wait( 0.5 );
	}
}

spawnWaveEnemies( wave )
{
	table = waveTable();
	types = tableLookup( table, 2, "" + wave, 5 );
	countsColumn = tableLookup( table, 2, "" + wave, 4 );
	if ( countsColumn == "" )
		countsColumn = tableLookup( table, 2, "" + wave, 6 );
	juggernauts = tableLookup( table, 2, "" + wave, 7 );
	aerial = tableLookup( table, 2, "" + wave, 8 );
	difficulty = tableLookup( table, 2, "" + wave, 3 );

	if ( difficulty == "" )
		difficulty = level.survival_difficulty;
	level.survival_difficulty = difficulty;

	tokens = [];
	if ( types != "" )
		tokens = strTok( types, " " );
	counts = [];
	if ( countsColumn != "" )
		counts = strTok( countsColumn, " " );

	spawned = 0;
	for ( i = 0; i < tokens.size; i++ )
	{
		classname = classForToken( tokens[ i ] );
		if ( !isDefined( classname ) )
		{
			codolprintln( "CoDOL survival: wave " + wave + " unknown token " + tokens[ i ] );
			continue;
		}

		count = 1;
		if ( i < counts.size && counts[ i ] != "" )
			count = int( counts[ i ] );

		for ( j = 0; j < count; j++ )
			if ( isDefined( spawnEnemy( classname, difficulty ) ) )
				spawned++;
	}

	// Juggernaut targets are one actor each (jug_regular jug_regular ...).
	if ( juggernauts != "" )
	{
		jugs = strTok( juggernauts, " " );
		for ( i = 0; i < jugs.size; i++ )
		{
			classname = classForToken( jugs[ i ] );
			if ( isDefined( classname ) && isDefined( spawnEnemy( classname, difficulty ) ) )
				spawned++;
		}
	}

	// Aerial support: counted and reported, never silently dropped.
	if ( aerial != "" )
	{
		air = strTok( aerial, " " );
		level.survival_aerial_pending = level.survival_aerial_pending + air.size;
		codolprintln( "CoDOL survival: wave " + wave + " air support x" + air.size + " not spawned (no vehicle driver port)" );
	}

	codolprintln( "CoDOL survival: wave " + wave + " spawned " + spawned + " enemies (" + difficulty + ")" );
	return spawned;
}

livingEnemies()
{
	living = 0;
	for ( i = 0; i < level.survival_enemies.size; i++ )
	{
		enemy = level.survival_enemies[ i ];
		if ( isDefined( enemy ) && isAlive( enemy ) )
			living++;
	}
	return living;
}

waitForLivingPlayer()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		if ( isDefined( survivalClosestPlayer( ( 0, 0, 0 ) ) ) )
			break;
		wait( 0.25 );
	}
	wait( 2.0 );
}

survivalLoop()
{
	level endon( "game_ended" );
	// Wait for the match to be live before the first wave.
	level waittill( "prematch_over" );

	level.survival_difficulty = "easy";
	collectSpawnTemplates();

	// Without a usable spawner no wave can be raised; say so and hold the match
	// instead of cycling twenty empty waves.
	if ( level.survival_spawn_templates.size == 0 )
	{
		codolprintln( "CoDOL survival: waves cannot start; the session zone authors no actor spawner" );
		return;
	}

	// Do not spawn Wave 1 while the server is empty; wait until a player has
	// spawned in so pointIsClear() excludes the player's spawn point.
	waitForLivingPlayer();

	for ( wave = 1; wave <= level.survival_waves; wave++ )
	{
		if ( isDefined( level.gameEnded ) && level.gameEnded )
			return;

		level.survival_wave = wave;
		level.survival_enemies = [];

		spawnWaveEnemies( wave );

		// Hold the wave until every spawned enemy is gone.
		while ( livingEnemies() > 0 && !( isDefined( level.gameEnded ) && level.gameEnded ) )
			wait( 2 );

		codolprintln( "CoDOL survival: wave " + wave + " cleared" );

		if ( wave < level.survival_waves )
			wait( level.survival_intermission );
	}

	level.survival_complete = true;
	codolprintln( "CoDOL survival: all waves cleared" );
}

start()
{
	init();

	if ( !isSession() )
		return;

	thread survivalLoop();
}

// Clean-room consumable token helpers backed by r1xo economy backend
// (50000 = respawn token, 60208 = ammoRefill, 60134 = repair_kit).
// Offline/sandbox mode remains playable via codol_backendOfflineTokens.
survival_await_token_result( req_id )
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "codol_token_result", got_id, ok, remaining, tx_key );
		if ( got_id == req_id )
		{
			res = spawnStruct();
			res.ok = ok;
			res.remaining = remaining;
			res.tx_key = tx_key;
			return res;
		}
	}
}

survival_try_consume_respawn_token()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	if ( !isDefined( self codol_getTokenCount( 50000 ) ) || self codol_getTokenCount( 50000 ) <= 0 )
		return false;
	req_id = self codol_consumeToken( 50000, 1, "surv_respawn" );
	if ( !isDefined( req_id ) || req_id <= 0 )
		return false;
	res = self survival_await_token_result( req_id );
	if ( !isDefined( res ) || !res.ok )
		return false;
	self iprintlnbold( "Respawn Token used (" + res.remaining + " left)." );
	return true;
}

survival_try_ammo_refill_token()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	if ( !isDefined( self codol_getTokenCount( 60208 ) ) || self codol_getTokenCount( 60208 ) <= 0 )
		return false;
	req_id = self codol_consumeToken( 60208, 1, "surv_ammo" );
	if ( !isDefined( req_id ) || req_id <= 0 )
		return false;
	res = self survival_await_token_result( req_id );
	if ( !isDefined( res ) || !res.ok )
		return false;
	weapons = self getWeaponsListAll();
	if ( !isDefined( weapons ) || weapons.size == 0 )
	{
		self codol_refundToken( res.tx_key );
		return false;
	}
	for ( i = 0; i < weapons.size; i++ )
	{
		w = weapons[ i ];
		if ( isDefined( w ) && w != "" && w != "none" )
			self giveMaxAmmo( w );
	}
	self iprintlnbold( "Ammo Refill used (" + res.remaining + " left)." );
	return true;
}

survival_try_repair_kit_token()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	if ( !isDefined( self codol_getTokenCount( 60134 ) ) || self codol_getTokenCount( 60134 ) <= 0 )
		return false;
	req_id = self codol_consumeToken( 60134, 1, "surv_repair" );
	if ( !isDefined( req_id ) || req_id <= 0 )
		return false;
	res = self survival_await_token_result( req_id );
	if ( !isDefined( res ) || !res.ok )
		return false;
	if ( !isAlive( self ) )
	{
		self codol_refundToken( res.tx_key );
		return false;
	}
	self.health = self.maxhealth;
	self iprintlnbold( "Repair Kit used (" + res.remaining + " left)." );
	return true;
}
