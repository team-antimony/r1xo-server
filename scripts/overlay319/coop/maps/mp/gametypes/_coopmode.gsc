// coop core: tuning, callbacks, spawn, loadout.  SPDX-License-Identifier: AGPL-3.0-or-later
//
// The coop counterpart of the multiplayer _gamelogic/_playerlogic/_damage
// trio, reduced to what a firing-range practice match needs to boot and hold a
// player.  It follows the same rule the zm tree follows: NOTHING IN THIS FILE
// MAY NAME A MULTIPLAYER MODULE.  A GSC `file::function` reference is a
// compile-time dependency, so naming maps\mp\_load or
// maps\mp\gametypes\_gamelogic would compile the whole multiplayer chain and
// precache common_gametype_mp assets into a match that mounted
// common_gametype_coop instead.  Every helper here is local or an engine
// builtin.
//
// DATA CONTRACT (all of it measured out of the game's own zones with
// tools/probe_zone319, never guessed):
//
//   * coop_train_mp_firingrange.ff carries exactly one addon_map_ents
//     (IW4 asset type 42, maps/mp/coop_train_mp_firingrange.mapents, 381
//     entities): one info_player_start_so, one
//     actor_ally_hero_quartermaster_so, and the practice-course furniture
//     (target groups dummies_shooting / dummies_cqb, weapon racks rack_1..12,
//     ammo_cache, pigeon_launcher, grenade_ring, testing_boards, ...).
//   * mp/coop_train_mp_firingrange_weapons.csv (stringtable in the same zone):
//     6 rows x 4 columns, column 0 the course index 0..5, columns 1..3 the
//     course weapon triplets (e.g. row 0: ak47_mp, mp5k_mp, cheytac_mp).
//   * vision/coop_train_mp_firingrange.vision (same zone) is the level's
//     vision set; the net-const string blocks name the client's expectation
//     (qmaster_firingrange_idle, FIRINGRANGE_* HUD keys, difficulty stars).
//   * common_gametype_coop.ff carries mp/cocoopmapsettings.csv (11 playlist
//     names x 2 columns; the second column's meaning is not established, so
//     nothing here reads it).
//
// The class table (mp/cocoopclasstable.csv, 15 loadouts) is NOT in the zones
// this match mounts; the mission's own weapons table above is, so the starting
// kit comes from there.  Every weapon is probed with precacheItem +
// getWeaponIndexFromName before use: a name the mounted coop zones do not
// number would otherwise be handed out invisible (the client numbers weapons
// per category tables, CODOL_319SelectCategoryTables).
//
// SCOPE.  Boot chain and per-player basics only: load, publish a gamestate,
// place the player at the map's own Spec Ops start, arm him, keep him alive.
// The course / timer / scoring layer (FIRINGRANGE_* HUD contract above) is the
// follow-on work.

init()
{
	level.isSP = false;

	// IW5 _globallogic::init sets the platform flag every shared gametype
	// script tests. Coop maps run _load -> _tweakables::init, which aborts on
	// `if ( level.console )` when the flag was never defined.
	level.ps3 = getDvar( "ps3Game" ) == "true";
	level.xenon = getDvar( "xenonGame" ) == "true";
	level.console = level.ps3 || level.xenon;

	// mp_playlists' `gametype coop` block carries no `teambased` line and
	// mp/gametypescptable.csv lists coop in its non-team half.  The engine
	// still needs a session team per player (allies; basemaps.arena gives
	// every coop_* entry allieschar "us_army").
	level.teamBased = false;
	level.gametype = "coop";
	level.players = [];

	level.coop_vision = undefined;
	level.coop_respawn_delay = 5;

	// Firing-range practice: no round economy.  Health is IW4 player health.
	level.coop_player_health = 100;

	level.gameEnded = false;
}

// --------------------------------------------------------------------------
// Level-script entry point.
//
// GScr_LoadScripts asks for exactly one module, maps/mp/<mapname>, for every
// asset category (src/scr_vm_main.c).  A coop match has two map spellings: the
// playlist name (coop_train_mp_firingrange) and the base level name
// (mp_firingrange); coop/maps/mp/ carries both and each calls this.  The
// vision name is passed in rather than taken from getDvar("mapname") because
// the vision ships in the session zone under the playlist spelling
// (vision/coop_train_mp_firingrange.vision) while the base zone may ship none.
// Applied here rather than in Callback_StartGameType because that is where the
// multiplayer level script applies it (maps\mp\_load::main(), which a coop
// match must not compile).
// --------------------------------------------------------------------------
levelMain( visionName )
{
	level.isSP = false;

	// Survival missions are coop-family sessions (codol_sessionMap
	// coop_survival_<level>): their rules module starts the wave loop, and the
	// vision ships under the session zone's own name, not the training one.
	if ( maps\mp\gametypes\_survival::isSession() )
	{
		visionName = getDvar( "codol_sessionMap" );
		maps\mp\_compass::setupMiniMap( maps\mp\_compass::materialForMap( getDvar( "mapname" ) ) );
		if ( !isDefined( level._r1_destructibles_init ) )
		{
			level._r1_destructibles_init = true;
			common_scripts\_destructible::init();
		}
		if ( !isDefined( level._r1_survival_started ) )
		{
			level._r1_survival_started = true;
			maps\mp\gametypes\_survival::start();
		}
	}

	if ( isDefined( visionName ) && visionName != "" )
	{
		level.coop_vision = visionName;
		VisionSetNaked( visionName, 0 );
		VisionSetPain( visionName );
	}
}

// --------------------------------------------------------------------------
// Loadout
// --------------------------------------------------------------------------

// Probe a candidate list in order and return the first name the mounted coop
// zones actually number.  Never returns a name the client cannot resolve.
resolveWeapon( candidates )
{
	for ( i = 0; i < candidates.size; i++ )
	{
		name = candidates[ i ];
		if ( !isDefined( name ) || name == "" )
			continue;

		precacheItem( name );
		if ( getWeaponIndexFromName( name ) > 0 )
			return name;
	}

	return undefined;
}

// The mission weapon table's row for a course (column 0 is the row index),
// probed; undefined when the zone does not number it.
courseWeapon( courseRow, column )
{
	name = tableLookup( "mp/coop_train_mp_firingrange_weapons.csv", 0, "" + courseRow, column );

	candidates = [];
	candidates[ candidates.size ] = name;
	return resolveWeapon( candidates );
}

resolveLoadout()
{
	// The weapon table lives in the training MISSION zone
	// (mp/coop_train_mp_firingrange_weapons.csv inside
	// coop_train_mp_firingrange.ff).  A base-spelling boot or a survival
	// session does not mount it, and this engine treats a tableLookup on an
	// absent stringtable as a hard error ("Could not load stringtable"), so
	// the lookup only runs when the mission session zone is the mounted one.
	session = getDvar( "codol_sessionMap" );
	if ( maps\mp\gametypes\_survival::isSession() )
	{
		precacheMenu( "changeclass_marines" );
		primaries = [];
		primaries[ 0 ] = "ak47_mp";
		primaries[ 1 ] = "m4_mp";
		primaries[ 2 ] = "mp5_mp";
		secondaries = [];
		secondaries[ 0 ] = "usp_mp";
		secondaries[ 1 ] = "m9_mp";
		secondaries[ 2 ] = "beretta_mp";
		level.coop_primary = resolveWeapon( primaries );
		level.coop_secondary = resolveWeapon( secondaries );
		lethals = [];
		lethals[ 0 ] = "frag_grenade_mp";
		tacticals = [];
		tacticals[ 0 ] = "flash_grenade_mp";
		level.coop_lethal = resolveWeapon( lethals );
		level.coop_tactical = resolveWeapon( tacticals );
		if ( isDefined( level.coop_primary ) )
			codolprintln( "CoDOL survival: fallback primary " + level.coop_primary );
		if ( isDefined( level.coop_secondary ) )
			codolprintln( "CoDOL survival: fallback secondary " + level.coop_secondary );
		return;
	}
	if ( !isDefined( session ) || !strStartsWith( session, "coop_train" ) )
	{
		codolprintln( "CoDOL coop: no training session zone; no course loadout" );
		return;
	}

	// The starting kit is course row 0's first two weapons.  The remaining
	// courses' triplets arm the rack stations (rack_1..12) when the course
	// layer lands.
	level.coop_primary = courseWeapon( 0, 1 );
	level.coop_secondary = courseWeapon( 0, 2 );

	if ( isDefined( level.coop_primary ) )
		codolprintln( "CoDOL coop: primary " + level.coop_primary );
	else
		codolprintln( "CoDOL coop: no primary from mp/coop_train_mp_firingrange_weapons.csv is mounted" );

	if ( isDefined( level.coop_secondary ) )
		codolprintln( "CoDOL coop: secondary " + level.coop_secondary );
}

profileClassIndex( idx )
{
	if ( !self codol_hasProfileUpload() )
		return -1;
	if ( !isDefined( idx ) || idx < 0 || idx >= 8 )
		return 0;
	return idx;
}

survivalEquipmentMounted( item )
{
	if ( !isDefined( item ) || item == "" || item == "none" || item == "specialty_null" )
		return false;
	if ( item == "specialty_blastshield" )
		return true;
	if ( item == "specialty_tacticalinsertion" )
		return codol_isWeaponMounted( "flare_mp" );
	if ( isSubStr( item, "_mp" ) )
		weapon = item;
	else
		weapon = item + "_mp";
	return codol_isWeaponMounted( weapon );
}

giveSurvivalEquipment( cls )
{
	equip = self common_scripts\_codol_equipment::codol_readEquipment( cls );
	if ( !survivalEquipmentMounted( equip[ 0 ] ) && isDefined( level.coop_lethal ) )
		equip[ 0 ] = level.coop_lethal;
	if ( !survivalEquipmentMounted( equip[ 1 ] ) && isDefined( level.coop_tactical ) )
		equip[ 1 ] = level.coop_tactical;
	self common_scripts\_codol_equipment::codol_giveEquipment( equip );
}

giveStartingLoadout()
{
	if ( maps\mp\gametypes\_survival::isSession() )
	{
		primary = undefined;
		secondary = undefined;
		cls = 0;
		if ( isDefined( self.class_num ) && self.class_num >= 0 && self.class_num < 8 )
			cls = self.class_num;
		if ( self codol_hasProfileUpload() )
		{
			w0 = self codol_getLoadoutWeapon( cls, 0 );
			w1 = self codol_getLoadoutWeapon( cls, 1 );
			if ( isDefined( w0 ) && w0 != "" && w0 != "none" && codol_weaponSourceAvailable( w0 ) )
				primary = w0;
			if ( isDefined( w1 ) && w1 != "" && w1 != "none" && codol_weaponSourceAvailable( w1 ) )
				secondary = w1;
		}
		if ( !isDefined( primary ) )
			primary = level.coop_primary;
		if ( !isDefined( secondary ) )
			secondary = level.coop_secondary;
		self takeAllWeapons();
		if ( isDefined( primary ) )
		{
			self giveWeapon( primary );
			self giveMaxAmmo( primary );
			self setSpawnWeapon( primary );
			self switchToWeapon( primary );
		}
		if ( isDefined( secondary ) && ( !isDefined( primary ) || secondary != primary ) )
		{
			self giveWeapon( secondary );
			self giveMaxAmmo( secondary );
			if ( !isDefined( primary ) )
			{
				self setSpawnWeapon( secondary );
				self switchToWeapon( secondary );
			}
		}
		self giveSurvivalEquipment( cls );
		return;
	}

	self takeAllWeapons();
	if ( isDefined( level.coop_primary ) )
	{
		self giveWeapon( level.coop_primary );
		self giveMaxAmmo( level.coop_primary );
		self setSpawnWeapon( level.coop_primary );
		self switchToWeapon( level.coop_primary );
	}

	if ( isDefined( level.coop_secondary ) )
	{
		self giveWeapon( level.coop_secondary );
		self giveMaxAmmo( level.coop_secondary );
	}
}

// --------------------------------------------------------------------------
// Spawning
//
// The map authors exactly one info_player_start_so (the addon_map_ents entity
// set, measured).  A player first reuses a start no player has taken yet;
// once every start is in use the pool recycles at random, so a second player
// still spawns even though the range has one authored start.  The base-map
// fallbacks are the ordinary multiplayer spawn classes of the level zone --
// the only other points a coop match sees (the coop addon ships none of its
// own for the base spelling), and the reason a base-spelling load still places
// a player somewhere legal.
// --------------------------------------------------------------------------
spawnClassnames()
{
	names = [];
	names[ names.size ] = "info_player_start_so";
	names[ names.size ] = "info_player_start";
	names[ names.size ] = "mp_tdm_spawn_allies_start";
	names[ names.size ] = "mp_dm_spawn";
	names[ names.size ] = "mp_tdm_spawn";

	return names;
}

pickStartingLocation()
{
	names = spawnClassnames();

	if ( !isDefined( level.coop_taken_spawns ) )
		level.coop_taken_spawns = [];

	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		for ( j = 0; j < points.size; j++ )
		{
			taken = false;
			for ( k = 0; k < level.coop_taken_spawns.size; k++ )
			{
				if ( level.coop_taken_spawns[ k ] == points[ j ] )
				{
					taken = true;
					break;
				}
			}
			if ( !taken )
			{
				level.coop_taken_spawns[ level.coop_taken_spawns.size ] = points[ j ];
				return points[ j ];
			}
		}
		if ( points.size )
			return points[ randomInt( points.size ) ];
	}

	return undefined;
}

configureMapCenter()
{
	if ( isDefined( level.mapCenter ) )
		return;

	names = spawnClassnames();
	hasPoint = false;
	minX = 0;
	minY = 0;
	minZ = 0;
	maxX = 0;
	maxY = 0;
	maxZ = 0;
	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		for ( j = 0; j < points.size; j++ )
		{
			org = points[ j ].origin;
			if ( !hasPoint )
			{
				minX = org[ 0 ];
				minY = org[ 1 ];
				minZ = org[ 2 ];
				maxX = org[ 0 ];
				maxY = org[ 1 ];
				maxZ = org[ 2 ];
				hasPoint = true;
			}
			else
			{
				if ( org[ 0 ] < minX ) minX = org[ 0 ];
				if ( org[ 1 ] < minY ) minY = org[ 1 ];
				if ( org[ 2 ] < minZ ) minZ = org[ 2 ];
				if ( org[ 0 ] > maxX ) maxX = org[ 0 ];
				if ( org[ 1 ] > maxY ) maxY = org[ 1 ];
				if ( org[ 2 ] > maxZ ) maxZ = org[ 2 ];
			}
		}
	}
	level.mapCenter = ( ( minX + maxX ) * 0.5, ( minY + maxY ) * 0.5, ( minZ + maxZ ) * 0.5 );
	setMapCenter( level.mapCenter );
	codolprintln( "CoDOL coop: map center=" + level.mapCenter );
}

scoreSurvivalRespawnPoint( pt )
{
	score = 0;
	if ( isDefined( level.players ) )
	{
		for ( pIdx = 0; pIdx < level.players.size; pIdx++ )
		{
			mate = level.players[ pIdx ];
			if ( !isDefined( mate ) || mate == self || !( mate maps\mp\gametypes\_survival::combatStanding() ) )
				continue;
			d = distance( pt.origin, mate.origin );
			if ( d < 900 )
				score += ( 900 - d );
		}
	}
	if ( isDefined( level.survival_live ) )
	{
		foreach ( enemy in level.survival_live )
		{
			if ( !isDefined( enemy ) || !isAlive( enemy ) )
				continue;
			ed = distance( pt.origin, enemy.origin );
			if ( ed < 450 )
				score -= ( 450 - ed ) * 3;
		}
	}
	return score;
}

pickSurvivalRespawnLocation()
{
	names = spawnClassnames();
	best = undefined;
	bestScore = -999999999;
	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		for ( j = 0; j < points.size; j++ )
		{
			score = self scoreSurvivalRespawnPoint( points[ j ] );
			if ( score > bestScore )
			{
				bestScore = score;
				best = points[ j ];
			}
		}
		if ( isDefined( best ) )
			return best;
	}
	return pickStartingLocation();
}

spawnPlayer()
{
	self endon( "disconnect" );

	spawnpoint = undefined;
	if ( maps\mp\gametypes\_survival::isSession() && isDefined( level.survival_wave ) && level.survival_wave > 0 )
		spawnpoint = self pickSurvivalRespawnLocation();
	if ( !isDefined( spawnpoint ) )
		spawnpoint = pickStartingLocation();
	if ( !isDefined( spawnpoint ) )
	{
		codolprintln( "CoDOL coop: no usable spawn point on " + getDvar( "mapname" ) );
		return;
	}

	// Non-team-based, but the engine still needs a session team; every coop
	// arena entry names us_army as allieschar.
	self.sessionteam = "allies";
	self.sessionstate = "playing";

	// self.statusicon is deliberately only ever cleared, never named: the
	// setter resolves the string against precached status-icon configstrings
	// and Scr_Errors fatally on a name that was not precached, and the
	// multiplayer chain that does that precaching is not compiled here.  The
	// empty string is the documented zero index.
	self.statusicon = "";

	self.maxhealth = level.coop_player_health;
	self.health = self.maxhealth;

	self spawn( spawnpoint.origin, spawnpoint.angles );
	self enableOffhandWeapons();

	self giveStartingLoadout();
	if ( maps\mp\gametypes\_survival::isSession() && !isDefined( self.survival_initialized ) )
	{
		self.survival_initialized = true;
		self maps\mp\gametypes\_survival::playerReady();
		self thread maps\mp\gametypes\_survival::playSpawnIntroCamera( spawnpoint );
	}
	self notify( "spawned_player" );
}

respawnPlayer()
{
	self notify( "coop_respawn" );
	self endon( "coop_respawn" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	wait( level.coop_respawn_delay );
	self spawnPlayer();
}

// --------------------------------------------------------------------------
// Callbacks
// --------------------------------------------------------------------------

gameObjectAllowed( tagString, allowed )
{
	names = strTok( tagString, " " );
	for ( k = 0; k < names.size; k++ )
	{
		for ( j = 0; j < allowed.size; j++ )
		{
			if ( names[ k ] == allowed[ j ] )
				return true;
		}
	}
	return false;
}

deleteUnreferencedGameObjects()
{
	allowed = [];
	allowed[ allowed.size ] = "coop";
	allowed[ allowed.size ] = "survival";
	allowed[ allowed.size ] = "survivalPlus";
	allowed[ allowed.size ] = "airdrop_pallet";
	allowed[ allowed.size ] = "all";

	removed = 0;
	entities = getEntArray();
	for ( i = 0; i < entities.size; i++ )
	{
		ent = entities[ i ];
		if ( !isDefined( ent.script_gameobjectname ) )
			continue;
		if ( gameObjectAllowed( ent.script_gameobjectname, allowed ) )
			continue;
		ent delete();
		removed++;
	}
	if ( removed > 0 )
		codolprintln( "CoDOL coop: deleted " + removed + " unreferenced script_gameobjectname entities" );
}

Callback_StartGameType()
{
	level.isSP = false;

	if ( !isDefined( level.players ) )
		level.players = [];

	level.gameEnded = false;
	level.coop_taken_spawns = [];

	deleteUnreferencedGameObjects();
	configureMapCenter();

	// Resolved here rather than in init() because Callback_StartGameType is
	// the precache window this server is demonstrably in (it is where the
	// multiplayer chain precaches every loadout weapon today).
	resolveLoadout();

	if ( maps\mp\gametypes\_survival::isSession() )
	{
		if ( !isDefined( level._r1_destructibles_init ) )
		{
			level._r1_destructibles_init = true;
			common_scripts\_destructible::init();
		}
		if ( !isDefined( level._r1_survival_started ) )
		{
			level._r1_survival_started = true;
			maps\mp\gametypes\_survival::start();
		}
	}

	level notify( "prematch_over" );
}

Callback_CodeEndGame()
{
	level.gameEnded = true;
}

Callback_PlayerConnect()
{
	self.statusicon = "";
	self waittill( "begin" );

	self.connected = true;
	level.players[ level.players.size ] = self;

	self.score = 0;
	self.deaths = 0;
	self.kills = 0;

	level notify( "connected", self );

	self thread spawnPlayer();
}

Callback_PlayerDisconnect()
{
	players = [];
	for ( i = 0; i < level.players.size; i++ )
	{
		if ( level.players[ i ] == self )
			continue;

		players[ players.size ] = level.players[ i ];
	}
	level.players = players;
	self.connected = false;
}

Callback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( level.gameEnded )
		return;
	if ( !isAlive( self ) || ( isDefined( self.sessionstate ) && self.sessionstate != "playing" ) )
		return;

	if ( maps\mp\gametypes\_survival::isSession() )
	{
		if ( isDefined( self.survival_intro_active ) && self.survival_intro_active )
			return;
		if ( isDefined( self.survival_downed ) && self.survival_downed )
			return;
		if ( isDefined( self.survival_revive_grace_until ) && getTime() < self.survival_revive_grace_until )
			return;
		iDamage = self maps\mp\gametypes\_r1xo_survival_hud_ext::absorbArmorDamage( iDamage );
		if ( iDamage <= 0 )
			return;
		if ( iDamage >= self.health )
		{
			self maps\mp\gametypes\_survival_laststand::enterDowned( eInflictor, eAttacker, sMeansOfDeath, sWeapon );
			return;
		}
	}

	self finishPlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

Callback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( isDefined( self.sessionstate ) && self.sessionstate == "dead" )
		return;

	self.sessionstate = "dead";
	self.deaths++;

	if ( maps\mp\gametypes\_survival::isSession() )
	{
		maps\mp\gametypes\_survival_laststand::checkTeamWipe();
		return;
	}

	self thread respawnPlayer();
}

// The firing range has no downed/bleed-out state: a lethal hit is a death and
// a short respawn, which is what a no-lives practice mode does.
// Survival intercepts lethal hits into Last Stand (self-revive / co-op revive / wipe).
Callback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( maps\mp\gametypes\_survival::isSession() )
	{
		self maps\mp\gametypes\_survival_laststand::enterDowned( eInflictor, eAttacker, sMeansOfDeath, sWeapon );
		return;
	}
	self Callback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}
