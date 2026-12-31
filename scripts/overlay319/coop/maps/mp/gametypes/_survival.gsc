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
	level.coop_survival_plus = ( getDvarInt( "scr_survival_plus_mode" ) != 0 || getDvarInt( "scr_survival_plus" ) != 0 );
	level.coop_survival_endless = ( getDvarInt( "scr_survival_unlimited_waves" ) != 0 || level.coop_survival_plus );
	level.coop_survival_hero = ( !level.coop_survival_endless && ( getDvarInt( "scr_survival_hero" ) != 0 || getDvarInt( "scr_coop_difficulty" ) >= 2 || getDvarInt( "g_gameskill" ) >= 2 ) );
	level.survival_wave = 0;
	level.survival_waves = 20;
	level.survival_wave_count = 20;
	level.survival_cleared = 0;
	level.survival_map_wave_table = waveTable();
	level.survival_enemies = [];
	level.survival_live = [];
	level.survival_remaining = 0;
	level.survival_order_seq = 0;
	level.turrets = [];
	level.survival_intermission = 12;
	level.survival_spawn_templates = [];
	level.survival_non_spawners = 0;
	level.survival_aerial_pending = 0;
	level.survival_lockers = getEntArray( "kiosk_locker", "targetname" );
	level.survival_groups = [];
	soSpawns = getEntArray( "info_player_start_so", "classname" );
	for ( gIdx = 0; gIdx < soSpawns.size; gIdx++ )
	{
		grp = spawnStruct();
		grp.points = [];
		grp.points[ 0 ] = soSpawns[ gIdx ];
		level.survival_groups[ level.survival_groups.size ] = grp;
	}
	level.survival_radar_slots = 32;
	level.survival_radar_used = [];

	precacheString( &"SURVIVAL_CURRENCY" );
	precacheString( &"MP_PLUS" );
	precacheString( &"SURVIVAL_TURRET_MONEY_HINT" );
	precacheString( &"SURVIVAL_WAVE_COUNTER_HARD" );
	precacheString( &"SURVIVAL_NEXT_WAVE_PART1" );
	precacheString( &"SURVIVAL_NEXT_WAVE_PART2" );
	precacheString( &"SURVIVAL_WAVE_TITLE" );
	precacheString( &"SURVIVAL_WAVE_SUCCESS_TITLE" );

	maps\mp\gametypes\_survival_laststand::init();
	maps\mp\gametypes\_survival_match::init();
	maps\mp\gametypes\_survival_economy::initMountedTurrets();
	maps\mp\gametypes\_survival_kiosk::init();
	maps\mp\gametypes\_survival_support::init();
	maps\mp\gametypes\_survival_backpack::init();
	maps\mp\gametypes\_survival_equipment::init();
	maps\mp\gametypes\_r1xo_survival_air::init();
	maps\mp\gametypes\_r1xo_survival_hud_ext::init();

	if ( level.coop_survival_plus )
	{
		maps\mp\gametypes\_survival_plus_enemies::init();
		maps\mp\gametypes\_survival_plus_events::init();
		maps\mp\gametypes\_survival_plus_support::init();
	}
	else if ( level.coop_survival_endless )
	{
		maps\mp\gametypes\_survival_endless::initMapRoster();
	}
}

playerReady()
{
	self.dogs_dont_instant_kill = true;
	if ( !isDefined( self.survival_cash ) )
	{
		startCash = 500;
		if ( isDefined( level.survival_wave ) && level.survival_wave > 1 )
			startCash = int( min( 5000, 500 + ( level.survival_wave - 1 ) * 250 ) );
		self.survival_cash = startCash;
	}
	if ( !isDefined( self.survival_armor ) )
		self.survival_armor = 0;
	self codol_publishSurvivalWallet( self.survival_cash, self maps\mp\gametypes\_survival_kiosk::availablePerks().size );
	self initSurvivalCornerHud();
	self maps\mp\gametypes\_r1xo_survival_hud_ext::initArmorHud();
	self maps\mp\gametypes\_survival_laststand::playerReady();
	self maps\mp\gametypes\_survival_economy::playerReady();
	self maps\mp\gametypes\_survival_support::playerReady();
	self thread maps\mp\gametypes\_survival_kiosk::watch();
	self thread maps\mp\gametypes\_survival_equipment::watchThrows();
	if ( level.coop_survival_plus )
	{
		self maps\mp\gametypes\_survival_plus_events::playerReady();
		self thread maps\mp\gametypes\_survival_kiosk::watchKeyHud();
	}
}

initSurvivalCornerHud()
{
	if ( isDefined( self.isbot ) && self.isbot )
		return;
	if ( !isDefined( self.survival_hud_wave ) )
	{
		w = newClientHudElem( self );
		w.horzAlign = "left";
		w.vertAlign = "bottom";
		w.alignX = "left";
		w.alignY = "bottom";
		w.x = 18;
		w.y = -42;
		w.font = "hudsmall";
		w.fontScale = 1.0;
		w.color = ( 0.72, 0.90, 1.0 );
		w.glowAlpha = 0;
		w.alpha = 1;
		w.archived = false;
		w.hidewheninmenu = true;
		w.label = &"SURVIVAL_WAVE_COUNTER_HARD";
		w setValue( max( 1, level.survival_wave ) );
		self.survival_hud_wave = w;
	}
	if ( !isDefined( self.survival_hud_cash ) )
	{
		c = newClientHudElem( self );
		c.horzAlign = "left";
		c.vertAlign = "bottom";
		c.alignX = "left";
		c.alignY = "bottom";
		c.x = 18;
		c.y = -18;
		c.font = "hudbig";
		c.fontScale = 0.85;
		c.color = ( 0.25, 0.90, 0.55 );
		c.glowAlpha = 0;
		c.alpha = 1;
		c.archived = false;
		c.hidewheninmenu = true;
		c.label = &"SURVIVAL_CURRENCY";
		c setValue( int( self.survival_cash ) );
		self.survival_hud_cash = c;
	}
}

updateCornerCash()
{
	if ( isDefined( self.survival_hud_cash ) && isDefined( self.survival_cash ) )
		self.survival_hud_cash setValue( int( self.survival_cash ) );
}

updateCornerWave( wave )
{
	if ( !isDefined( level.players ) )
		return;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( isDefined( p ) && isDefined( p.survival_hud_wave ) )
			p.survival_hud_wave setValue( wave );
	}
}

playSpawnIntroCamera( spawnpoint )
{
	self endon( "disconnect" );
	if ( isDefined( self.isbot ) && self.isbot )
		return;
	if ( !isDefined( spawnpoint ) || ( isDefined( level.gameEnded ) && level.gameEnded ) )
		return;
	self.survival_intro_done = true;
	self.survival_intro_active = true;

	eye = spawnpoint.origin + ( 0, 0, 60 );
	look = spawnpoint.angles;
	top = eye + ( 0, 0, 1200 );
	cam = spawn( "script_model", top );
	cam setModel( "tag_origin" );
	cam.angles = ( 90, look[ 1 ], 0 );
	self thread cleanupIntroCameraOnExit( cam );

	// Keep the player safely on the ground and use cameraLinkTo instead of
	// lifting the player hull 1200 units into skybox hurt triggers / fall distance.
	self freezeControls( true );
	self disableWeapons();
	self cameraLinkTo( cam, "tag_origin" );
	wait( 0.2 );

	shoulder = eye + ( 0, 0, 320 );
	cam moveTo( shoulder, 0.9, 0.35, 0.15 );
	cam waittill( "movedone" );

	sight = bulletTrace( eye, shoulder, false, self );
	if ( sight["fraction"] < 1 )
		cam.origin = eye + ( sight["position"] - eye ) * 0.85;
	cam moveTo( eye, 0.35, 0, 0.15 );
	cam rotateTo( look, 0.35, 0.05, 0.15 );
	cam waittill( "movedone" );

	self cameraUnlink();
	self setPlayerAngles( look );
	self freezeControls( false );
	self enableWeapons();
	self.survival_intro_active = false;
	self notify( "survival_intro_finished" );
	if ( isDefined( cam ) )
		cam delete();
}

cleanupIntroCameraOnExit( cam )
{
	self endon( "survival_intro_finished" );
	self waittill( "disconnect" );
	if ( isDefined( cam ) )
		cam delete();
}

addRadar( icon, friendly )
{
	if ( !isDefined( level.survival_radar_slots ) || level.survival_radar_slots <= 0 )
		return;
	if ( isDefined( self.survival_radar_obj ) )
		return;
	for ( slot = 0; slot < level.survival_radar_slots; slot++ )
	{
		if ( !isDefined( level.survival_radar_used[ slot ] ) )
		{
			level.survival_radar_used[ slot ] = self;
			self.survival_radar_obj = slot;
			objective_add( slot, "active", self.origin );
			if ( isDefined( icon ) && icon != "" )
				objective_icon( slot, icon );
			objective_onentity( slot, self );
			return;
		}
	}
}

removeRadar()
{
	if ( !isDefined( self.survival_radar_obj ) )
		return;
	slot = self.survival_radar_obj;
	self.survival_radar_obj = undefined;
	objective_delete( slot );
	if ( isDefined( level.survival_radar_used ) )
		level.survival_radar_used[ slot ] = undefined;
}

isCanine( type )
{
	if ( !isDefined( type ) )
		return false;
	return type == "dog_reg" || type == "dog_splode" || type == "wolf_reg" || type == "wolf_splode";
}

combatStanding()
{
	return self maps\mp\gametypes\_survival_laststand::standing();
}

nearestPlayer( origin, standingOnly )
{
	return survivalClosestPlayer( origin, standingOnly );
}

waveSpecialists( table, rowKey )
{
	out = [];
	if ( !isDefined( table ) || table == "" || !isDefined( rowKey ) )
		return out;
	types = tableLookup( table, 0, rowKey, 5 );
	if ( isDefined( types ) && types != "" )
	{
		parts = strTok( types, " " );
		for ( i = 0; i < parts.size; i++ )
			out[ out.size ] = parts[ i ];
	}
	jugs = tableLookup( table, 0, rowKey, 7 );
	if ( isDefined( jugs ) && jugs != "" )
	{
		jparts = strTok( jugs, " " );
		for ( i = 0; i < jparts.size; i++ )
			out[ out.size ] = jparts[ i ];
	}
	return out;
}

announce( alias )
{
	if ( !isDefined( alias ) || alias == "" || !isDefined( level.players ) )
		return;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( isDefined( p ) && !( isDefined( p.isbot ) && p.isbot ) )
			p playLocalSound( alias );
	}
}

airEntryRoute( player )
{
	return maps\mp\gametypes\_r1xo_survival_air::airEntryRoute( player );
}

spawnGround( type, point )
{
	classname = classForToken( type );
	if ( !isDefined( classname ) )
		return undefined;
	difficulty = level.survival_difficulty;
	if ( !isDefined( difficulty ) || difficulty == "" )
		difficulty = "regular";
	enemy = spawnEnemy( classname, difficulty );
	if ( isDefined( enemy ) && isDefined( point ) && isDefined( point.origin ) )
	{
		ang = ( 0, 0, 0 );
		if ( isDefined( point.angles ) )
			ang = point.angles;
		enemy forceteleport( point.origin, ang );
	}
	return enemy;
}

heroWaveSpec( wave )
{
	spec = spawnStruct();
	spec.difficulty = "regular";
	spec.types = "easy";
	spec.counts = "12";
	spec.jugs = "";
	spec.aerial = "";
	if ( wave == 1 )      { spec.difficulty = "easy";     spec.types = "easy armored";                 spec.counts = "12 1"; }
	else if ( wave == 2 ) { spec.difficulty = "easy";     spec.types = "easy dog_reg";                 spec.counts = "12 2"; }
	else if ( wave == 3 ) { spec.difficulty = "regular";  spec.types = "regular sniper";               spec.counts = "12 1";   spec.aerial = "chopper"; }
	else if ( wave == 4 ) { spec.difficulty = "regular";  spec.types = "regular armored";              spec.counts = "12 2"; }
	else if ( wave == 5 ) { spec.difficulty = "regular";  spec.types = "regular dog_reg martyrdom";    spec.counts = "12 4 2"; spec.jugs = "jug_regular"; }
	else if ( wave == 6 ) { spec.difficulty = "regular";  spec.types = "regular martyrdom armored";    spec.counts = "8 3 2";  spec.aerial = "chopper chopper"; }
	else if ( wave == 7 ) { spec.difficulty = "hardened"; spec.types = "hardened martyrdom";           spec.counts = "10 2"; }
	else if ( wave == 8 ) { spec.difficulty = "hardened"; spec.types = "hardened martyrdom dog_reg";   spec.counts = "10 2 2"; spec.jugs = "jug_explosive"; spec.aerial = "chopper"; }
	else if ( wave == 9 ) { spec.difficulty = "hardened"; spec.types = "hardened dog_splode armored";  spec.counts = "12 2 3"; }
	else if ( wave == 10 ){ spec.difficulty = "hardened"; spec.types = "hardened armored martyrdom";   spec.counts = "14 2 2"; spec.jugs = "jug_explosive jug_regular"; spec.aerial = "chopper"; }
	else if ( wave == 11 ){ spec.difficulty = "elite";    spec.types = "elite armored sniper";         spec.counts = "14 4 3"; }
	else if ( wave == 12 ){ spec.difficulty = "hardened"; spec.types = "hardened martyrdom sniper";    spec.counts = "16 2 2"; spec.jugs = "jug_regular"; }
	else if ( wave == 13 ){ spec.difficulty = "veteran";  spec.types = "veteran armored dog_reg";      spec.counts = "18 2 2"; spec.aerial = "chopper chopper"; }
	else if ( wave == 14 ){ spec.difficulty = "elite";    spec.types = "elite martyrdom";              spec.counts = "18 3";   spec.jugs = "jug_explosive"; }
	else if ( wave == 15 ){ spec.difficulty = "elite";    spec.types = "elite dog_splode armored";     spec.counts = "20 2 3"; spec.jugs = "jug_regular jug_explosive"; spec.aerial = "chopper chopper"; }
	else if ( wave == 16 ){ spec.difficulty = "elite";    spec.types = "elite dog_splode";             spec.counts = "22 2";   spec.aerial = "chopper chopper"; }
	else if ( wave == 17 ){ spec.difficulty = "elite";    spec.types = "elite armored";                spec.counts = "22 3";   spec.jugs = "jug_explosive jug_explosive"; spec.aerial = "missile_chopper chopper"; }
	else if ( wave == 18 ){ spec.difficulty = "elite";    spec.types = "elite armored sniper";         spec.counts = "24 2 2"; spec.aerial = "missile_chopper"; }
	else if ( wave == 19 ){ spec.difficulty = "elite";    spec.types = "elite martyrdom dog_splode";   spec.counts = "24 2 2"; spec.jugs = "jug_explosive"; spec.aerial = "chopper chopper"; }
	else                  { spec.difficulty = "elite";    spec.types = "elite armored sniper";         spec.counts = "26 3 4"; spec.jugs = "jug_regular jug_explosive"; spec.aerial = "missile_chopper chopper"; }
	return spec;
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
setupCanineActor( type, body )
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
	self.meleeattackdist = 80;
	self.meleeDamage = 35;
}

setupActorCombatBand( type )
{
	self.survival_fire_weapon = survivalFireWeapon( type );
	self.survival_fire_range = survivalFireRange( type );
	if ( type == "sniper" )
		self.survival_sidearm = true;
	if ( self.survival_shield )
	{
		self setEngagementMinDist( 0, 0 );
		self setEngagementMaxDist( 96, 200 );
		self.meleeattackdist = 84;
	}
	else
	{
		self setEngagementMinDist( 128, 0 );
		self setEngagementMaxDist( 224, 900 );
		self.meleeattackdist = 64;
	}
}

setupActor( type, body )
{
	self.animTree = "generic_human.atr";
	self.team = "axis";
	self.type = "soldier";
	self.survival_type = type;
	self.survival_shield = ( type == "riotshield" || type == "jug_riotshield" );
	self.csvInclude = "";

	health = tableLookup( "mp/survival_ai_types.csv", 0, type, 6 );
	speed = tableLookup( "mp/survival_ai_types.csv", 0, type, 7 );
	accuracy = tableLookup( "mp/survival_ai_types.csv", 0, type, 9 );

	self.health = 100;
	if ( isDefined( health ) && health != "" )
		self.health = int( health );
	self.accuracy = 1;
	if ( isDefined( accuracy ) && accuracy != "" )
		self.accuracy = float( accuracy );
	if ( isDefined( speed ) && speed != "" )
		self.survival_speed = float( speed );

	if ( isCanine( type ) )
	{
		self setupCanineActor( type, body );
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

	self setupActorCombatBand( type );
	self attachSurvivalWeapon( type );
}

survivalFireRange( type )
{
	if ( type == "sniper" )
		return 1600;
	if ( type == "rpg" || type == "demolitionist" || getSubStr( type, 0, 4 ) == "jug_" )
		return 1100;
	return 900;
}

survivalFireWeapon( type )
{
	fromTable = tableLookup( "mp/survival_ai_types.csv", 0, type, 4 );
	if ( isDefined( fromTable ) && fromTable != "" && fromTable != "none" )
	{
		parts = strTok( fromTable, "|" );
		if ( parts.size > 0 && codol_isWeaponMounted( parts[ 0 ] ) )
			return parts[ 0 ];
	}
	fallbacks = [];
	if ( type == "rpg" )
		fallbacks[ fallbacks.size ] = "rpg_mp";
	fallbacks[ fallbacks.size ] = "ak47_mp";
	fallbacks[ fallbacks.size ] = "m4_mp";
	fallbacks[ fallbacks.size ] = "usp_mp";
	fallbacks[ fallbacks.size ] = "beretta_mp";
	fallbacks[ fallbacks.size ] = "defaultweapon_mp";
	for ( i = 0; i < fallbacks.size; i++ )
	{
		if ( codol_isWeaponMounted( fallbacks[ i ] ) )
			return fallbacks[ i ];
	}
	return "defaultweapon_mp";
}

attachSurvivalWeapon( type )
{
	wmodel = survivalWeaponModel( type );
	if ( isDefined( wmodel ) && wmodel != "" && wmodel != "tag_origin" &&
	     isDefined( level.survival_weapon_models ) && isDefined( level.survival_weapon_models[ wmodel ] ) )
	{
		self attach( wmodel, "tag_weapon_right", true );
		self.survival_weapon_model = wmodel;
		return;
	}
	if ( !self.survival_shield && isDefined( self.survival_fire_weapon ) &&
	     self.survival_fire_weapon != "" && self.survival_fire_weapon != "defaultweapon_mp" )
	{
		self codol_setActorWeapon( self.survival_fire_weapon );
	}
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
	// attach only role-appropriate mounted weapon props (no sci-fi store props).
	m = [];
	if ( type == "riotshield" || type == "jug_riotshield" )
		m[ m.size ] = "weapon_riot_shield_mp";
	else if ( type == "rpg" )
		m[ m.size ] = "wea_rpg_rpg_blk_stow";
	else if ( type == "demolitionist" )
		m[ m.size ] = "wea_at4_at4_blk_stow";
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
		if ( !isDefined( level.survival_fire_weapons ) )
			level.survival_fire_weapons = [];
		fweapon = survivalFireWeapon( type );
		if ( isDefined( fweapon ) && !isDefined( level.survival_fire_weapons[ fweapon ] ) )
		{
			precacheItem( fweapon );
			codol_getActorWeaponRecipe( fweapon );
			level.survival_fire_weapons[ fweapon ] = true;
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
	enemy.goalradius = 64;
	enemy.closeengageradius = 280;
	enemy.closeenemylocked = false;
	enemy.survival_order = level.survival_order_seq;
	level.survival_order_seq++;
	enemy.survival_side = 1;
	if ( enemy.survival_order % 2 == 1 )
		enemy.survival_side = -1;
	if ( !isDefined( enemy.survival_type ) )
		enemy.survival_type = "regular";
	if ( !isDefined( enemy.survival_shield ) )
		enemy.survival_shield = false;

	level.survival_enemies[ level.survival_enemies.size ] = enemy;
	level.survival_live[ enemy getEntityNumber() ] = enemy;
	level.survival_remaining++;
	if ( isDefined( level.coop_survival_hero ) && level.coop_survival_hero && isDefined( enemy.health ) && enemy.health > 0 )
	{
		enemy.health = int( enemy.health * 1.35 );
		enemy.maxhealth = enemy.health;
	}
	if ( isDefined( level.coop_survival_endless ) && level.coop_survival_endless && isDefined( level.survival_wave ) && level.survival_wave > level.survival_wave_count )
		enemy maps\mp\gametypes\_survival_endless::scaleHealth( level.survival_wave, enemy.survival_type );
	if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
		enemy maps\mp\gametypes\_survival_plus_enemies::track();
	enemy thread survivalTrackDeath();
	if ( !isCanine( enemy.survival_type ) && !enemy.survival_shield )
		enemy thread maps\mp\gametypes\_survival_movement::think();
	enemy thread survivalCombatThink();
	return enemy;
}

survivalTrackDeath()
{
	entNum = self getEntityNumber();
	enemyType = self.survival_type;
	self waittill( "death", attacker, damage, sMeansOfDeath, sWeapon, vDir, sHitLoc );
	self removeRadar();
	if ( isDefined( level.survival_live ) )
		level.survival_live[ entNum ] = undefined;
	if ( level.survival_remaining > 0 )
		level.survival_remaining--;
	if ( isDefined( self.origin ) )
		maps\mp\gametypes\_r1xo_survival_hud_ext::maybeDropScavenger( self.origin, attacker );
	if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.survival_cash ) )
	{
		bountyStr = tableLookup( "mp/survival_ai_types.csv", 0, enemyType, 10 );
		bountyBase = 100;
		if ( isDefined( bountyStr ) && bountyStr != "" && int( bountyStr ) > 0 )
			bountyBase = int( bountyStr );
		cashEarned = attacker maps\mp\gametypes\_survival_economy::creditKill( bountyBase, sHitLoc, sWeapon, sMeansOfDeath );
		attacker codol_publishSurvivalWallet( attacker.survival_cash, -1 );
		attacker thread maps\mp\gametypes\_survival_economy::showKillReward( cashEarned, bountyBase );
		attacker.kills++;
		attacker.score += bountyBase;
		headshot = isDefined( sHitLoc ) && ( sHitLoc == "head" || sHitLoc == "helmet" );
		attacker maps\mp\gametypes\_survival_medals::actorKilled( self, headshot, sMeansOfDeath, sWeapon );
		attacker maps\mp\gametypes\_survival_match::recordKillChallenge( enemyType, sMeansOfDeath );
		if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
			attacker maps\mp\gametypes\_survival_plus_events::recordKill( headshot );
		if ( randomInt( 4 ) == 0 )
			self maps\mp\gametypes\_survival_economy::dropWallet();
	}
}

survivalClosestPlayer( origin, standingOnly )
{
	best = undefined;
	bestDistSq = 999999999;
	if ( !isDefined( level.players ) )
		return undefined;
	requireStanding = isDefined( standingOnly ) && standingOnly;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( !isDefined( p ) || !isAlive( p ) )
			continue;
		if ( isDefined( p.sessionstate ) && p.sessionstate != "playing" )
			continue;
		if ( requireStanding && !( p combatStanding() ) )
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

survivalBurstConfig( type )
{
	cfg = spawnStruct();
	cfg.rounds = 3;
	cfg.shotDelay = 0.16;
	cfg.burstDelay = 1.4;
	cfg.spread = 34;
	if ( type == "sniper" )
	{
		cfg.rounds = 1;
		cfg.shotDelay = 0.2;
		cfg.burstDelay = 2.0;
		cfg.spread = 10;
	}
	else if ( type == "rpg" || type == "demolitionist" )
	{
		cfg.rounds = 1;
		cfg.shotDelay = 0.2;
		cfg.burstDelay = 2.8;
		cfg.spread = 24;
	}
	else if ( getSubStr( type, 0, 4 ) == "jug_" )
	{
		cfg.rounds = 5;
		cfg.shotDelay = 0.11;
		cfg.burstDelay = 0.9;
		cfg.spread = 32;
	}
	return cfg;
}

survivalFireBurst( target, cfg )
{
	if ( !isDefined( self.survival_fire_weapon ) || !isDefined( target ) )
		return;
	acc = 0.5;
	if ( isDefined( self.accuracy ) && self.accuracy > 0 )
		acc = self.accuracy;
	if ( acc > 1.2 )
		acc = 1.2;
	scale = 1.45 - acc * 0.7;
	if ( lengthSquared( self getVelocity() ) > 100 )
		scale = scale * 1.35;
	spread = cfg.spread * scale;

	self.survival_firing = true;
	self notify( "survival_fire_burst" );
	// Brief aim-in beat so the soldier shoulders their weapon before shooting.
	wait( 0.25 );
	for ( shot = 0; shot < cfg.rounds; shot++ )
	{
		if ( !isAlive( self ) || !( target combatStanding() ) )
		{
			self.survival_firing = false;
			return;
		}
		eye = self getEye();
		aim = target getShootAtPos();
		dir = vectorNormalize( aim - eye );
		muzzle = eye + dir * 24;
		if ( !bulletTracePassed( muzzle, aim, false, self ) )
		{
			self.survival_firing = false;
			return;
		}
		jitter = ( randomFloatRange( 0 - spread, spread ), randomFloatRange( 0 - spread, spread ), randomFloatRange( 0 - spread * 0.6, spread * 0.6 ) );
		magicBullet( self.survival_fire_weapon, muzzle, aim + jitter, self );
		self maps\mp\gametypes\_r1xo_survival_hud_ext::revealOnShot();
		self.survival_last_sight = getTime();
		self.survival_peek_fired = true;
		self notify( "survival_shot_fired" );
		if ( shot + 1 < cfg.rounds )
			wait( cfg.shotDelay );
	}
	self.survival_firing = false;
	if ( !isDefined( self.survival_burst_count ) )
		self.survival_burst_count = 0;
	self.survival_burst_count++;
	if ( self.survival_burst_count >= 4 )
	{
		self.survival_burst_count = 0;
		self.survival_reload_pending = true;
		self notify( "survival_reload" );
	}
}

survivalTryMelee( target, reach, dmg )
{
	if ( !( target combatStanding() ) )
		return false;
	if ( abs( self.origin[ 2 ] - target.origin[ 2 ] ) > 36 )
		return false;
	if ( distanceSquared( self.origin, target.origin ) > reach * reach )
		return false;
	self.survival_melee_swing = getTime();
	self notify( "survival_melee" );
	target doDamage( dmg, self.origin, self, self );
	return true;
}

survivalPickTarget()
{
	if ( isDefined( self.survival_move_target ) && self.survival_move_target combatStanding() )
		return self.survival_move_target;
	return survivalClosestPlayer( self.origin, true );
}

survivalCombatThink()
{
	self endon( "death" );
	level endon( "game_ended" );

	canine = isCanine( self.survival_type );
	shield = self.survival_shield;
	cfg = survivalBurstConfig( self.survival_type );
	rangeSq = 900 * 900;
	if ( isDefined( self.survival_fire_range ) )
		rangeSq = self.survival_fire_range * self.survival_fire_range;

	for ( ;; )
	{
		target = self survivalPickTarget();
		if ( !isDefined( target ) )
		{
			if ( !self.ignoreall )
				self setGoalPos( self.origin );
			wait( 0.35 );
			continue;
		}
		if ( canine || shield )
		{
			if ( !self.ignoreall )
				self setGoalPos( target.origin );
			reach = 76;
			dmg = 35;
			if ( shield )
			{
				reach = 84;
				dmg = 45;
			}
			if ( self survivalTryMelee( target, reach, dmg ) )
			{
				wait( 1.0 );
				continue;
			}
			wait( 0.25 );
			continue;
		}
		if ( !( isDefined( self.survival_firing ) && self.survival_firing ) && self survivalTryMelee( target, 68, 35 ) )
		{
			wait( 0.95 );
			continue;
		}
		if ( !self.ignoreall )
			self setGoalPos( target.origin );
		if ( isDefined( self.survival_move_phase ) && self.survival_move_phase == "hidden" )
		{
			wait( 0.2 );
			continue;
		}
		distSq = distanceSquared( self.origin, target.origin );
		if ( distSq > 68 * 68 && distSq <= rangeSq && self canSee( target ) )
		{
			self survivalFireBurst( target, cfg );
			wait( cfg.burstDelay );
			continue;
		}
		wait( 0.25 );
	}
}

spawnWaveJuggernauts( juggernauts, difficulty )
{
	spawned = 0;
	if ( juggernauts == "" )
		return 0;
	jugs = strTok( juggernauts, " " );
	for ( i = 0; i < jugs.size; i++ )
	{
		classname = classForToken( jugs[ i ] );
		if ( isDefined( classname ) && isDefined( spawnEnemy( classname, difficulty ) ) )
			spawned++;
	}
	return spawned;
}

spawnWaveEnemies( wave )
{
	spawned = 0;
	if ( isDefined( level.coop_survival_endless ) && level.coop_survival_endless && wave > level.survival_wave_count )
	{
		playerCount = maps\mp\gametypes\_survival_endless::wavePlayerCount();
		roster = maps\mp\gametypes\_survival_endless::groundRoster( wave, min( 2, playerCount ) );
		if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
			roster = maps\mp\gametypes\_survival_plus_enemies::highGround( wave, roster );
		level.survival_difficulty = "elite";
		for ( i = 0; i < roster.size; i++ )
		{
			classname = classForToken( roster[ i ] );
			if ( isDefined( classname ) && isDefined( spawnEnemy( classname, level.survival_difficulty ) ) )
				spawned++;
		}
		airRoster = maps\mp\gametypes\_survival_endless::airRoster( wave );
		if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
			airRoster = maps\mp\gametypes\_survival_plus_enemies::highAir( wave, airRoster );
		for ( a = 0; a < airRoster.size; a++ )
		{
			if ( isDefined( maps\mp\gametypes\_r1xo_survival_air::spawnChopper( airRoster[ a ], wave ) ) )
				spawned++;
		}
		codolprintln( "CoDOL survival: endless wave " + wave + " spawned " + spawned + " hostiles" );
		return spawned;
	}

	if ( isDefined( level.coop_survival_hero ) && level.coop_survival_hero )
	{
		h = heroWaveSpec( wave );
		types = h.types;
		countsColumn = h.counts;
		juggernauts = h.jugs;
		aerial = h.aerial;
		difficulty = h.difficulty;
	}
	else
	{
		table = waveTable();
		types = tableLookup( table, 2, "" + wave, 5 );
		countsColumn = tableLookup( table, 2, "" + wave, 4 );
		if ( countsColumn == "" )
			countsColumn = tableLookup( table, 2, "" + wave, 6 );
		juggernauts = tableLookup( table, 2, "" + wave, 7 );
		aerial = tableLookup( table, 2, "" + wave, 8 );
		difficulty = tableLookup( table, 2, "" + wave, 3 );
	}

	if ( difficulty == "" )
		difficulty = level.survival_difficulty;
	level.survival_difficulty = difficulty;

	tokens = [];
	if ( types != "" )
		tokens = strTok( types, " " );
	counts = [];
	if ( countsColumn != "" )
		counts = strTok( countsColumn, " " );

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

	spawned += spawnWaveJuggernauts( juggernauts, difficulty );
	if ( aerial != "" )
	{
		air = strTok( aerial, " " );
		for ( a = 0; a < air.size; a++ )
		{
			if ( isDefined( maps\mp\gametypes\_r1xo_survival_air::spawnChopper( air[ a ], wave ) ) )
				spawned++;
		}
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

announceWave( wave )
{
	updateCornerWave( wave );
	banner = newHudElem();
	banner.horzAlign = "center";
	banner.vertAlign = "top";
	banner.alignX = "center";
	banner.alignY = "top";
	banner.x = 0;
	banner.y = 66;
	banner.font = "hudbig";
	banner.fontScale = 0.85;
	banner.color = ( 0.35, 0.80, 1.0 );
	banner.alpha = 0;
	banner.archived = false;
	banner.hidewheninmenu = true;
	banner setText( &"SURVIVAL_WAVE_TITLE" );
	banner thread animateBannerInAndFade( 82, 2.5 );
}

animateBannerInAndFade( targetY, holdDelay )
{
	wait( 0.05 );
	if ( !isDefined( self ) )
		return;
	self fadeOverTime( 0.3 );
	self.alpha = 1;
	self moveOverTime( 0.3 );
	self.y = targetY;
	wait( holdDelay );
	if ( !isDefined( self ) )
		return;
	self fadeOverTime( 0.45 );
	self.alpha = 0;
	wait( 0.45 );
	if ( isDefined( self ) )
		self destroy();
}

showWaveCountdown( nextWave, seconds )
{
	level endon( "game_ended" );
	if ( seconds <= 0 )
		return;

	hdr = newHudElem();
	hdr.horzAlign = "center";
	hdr.vertAlign = "top";
	hdr.alignX = "center";
	hdr.alignY = "top";
	hdr.x = 0;
	hdr.y = 74;
	hdr.font = "objective";
	hdr.fontScale = 1.4;
	hdr.color = ( 0.35, 0.80, 1.0 );
	hdr.alpha = 1;
	hdr.archived = false;
	hdr.hidewheninmenu = true;
	hdr.label = &"SURVIVAL_NEXT_WAVE_PART1";
	hdr setValue( nextWave );

	tmr = newHudElem();
	tmr.horzAlign = "center";
	tmr.vertAlign = "top";
	tmr.alignX = "center";
	tmr.alignY = "top";
	tmr.x = 0;
	tmr.y = 96;
	tmr.font = "bigfixed";
	tmr.fontScale = 1.35;
	tmr.color = ( 0.85, 0.95, 1.0 );
	tmr.alpha = 1;
	tmr.archived = false;
	tmr.hidewheninmenu = true;
	tmr setTimer( seconds );

	wait( seconds );
	if ( isDefined( hdr ) )
		hdr destroy();
	if ( isDefined( tmr ) )
		tmr destroy();
}

awardWaveClear( wave )
{
	maps\mp\gametypes\_survival_economy::settleWave();
	clearBanner = newHudElem();
	clearBanner.horzAlign = "center";
	clearBanner.vertAlign = "top";
	clearBanner.alignX = "center";
	clearBanner.alignY = "top";
	clearBanner.x = 0;
	clearBanner.y = 66;
	clearBanner.font = "hudbig";
	clearBanner.fontScale = 0.85;
	clearBanner.color = ( 0.35, 0.90, 0.60 );
	clearBanner.alpha = 0;
	clearBanner.archived = false;
	clearBanner.hidewheninmenu = true;
	clearBanner.label = &"SURVIVAL_WAVE_SUCCESS_TITLE";
	clearBanner setValue( wave );
	clearBanner thread animateBannerInAndFade( 82, 2.2 );

	if ( !isDefined( level.players ) )
		return;
	bonus = 500 + wave * 100;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( !isDefined( p ) )
			continue;
		if ( isDefined( p.survival_cash ) )
		{
			p.survival_cash += bonus;
			p codol_publishSurvivalWallet( p.survival_cash, -1 );
			p updateCornerCash();
		}
		if ( isDefined( p.survival_bled_out ) && p.survival_bled_out )
		{
			p.survival_bled_out = false;
			p thread maps\mp\gametypes\_coopmode::spawnPlayer();
		}
	}
}

survivalLoop()
{
	level endon( "game_ended" );
	// Wait for the match to be live before the first wave.
	level waittill( "prematch_over" );

	level.survival_difficulty = "easy";
	collectSpawnTemplates();
	maps\mp\gametypes\_survival_cover::init();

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
	showWaveCountdown( 1, 5 );

	wave = 0;
	for ( ;; )
	{
		wave++;
		if ( !level.coop_survival_endless && wave > level.survival_waves )
			break;
		if ( isDefined( level.gameEnded ) && level.gameEnded )
			return;

		level.survival_wave = wave;
		level.survival_enemies = [];
		maps\mp\gametypes\_survival_economy::beginWave();
		if ( level.coop_survival_plus )
		{
			maps\mp\gametypes\_survival_plus_airdrop::waveStarted( wave );
			maps\mp\gametypes\_survival_plus_events::waveStarted( wave );
		}
		announceWave( wave );
		spawnWaveEnemies( wave );

		// Hold the wave until every spawned enemy (ground + air) is gone.
		while ( livingEnemies() > 0 && !( isDefined( level.gameEnded ) && level.gameEnded ) )
			wait( 2 );

		if ( isDefined( level.gameEnded ) && level.gameEnded )
			return;

		level.survival_cleared = wave;
		codolprintln( "CoDOL survival: wave " + wave + " cleared" );
		if ( level.coop_survival_plus )
		{
			maps\mp\gametypes\_survival_plus_events::waveCleared();
			maps\mp\gametypes\_survival_plus_airdrop::waveCleared( wave );
		}
		if ( level.coop_survival_endless )
			maps\mp\gametypes\_survival_match::recordEndlessMilestone( wave );
		awardWaveClear( wave );

		if ( level.coop_survival_endless || wave < level.survival_waves )
		{
			wait( 3.0 );
			if ( isDefined( level.gameEnded ) && level.gameEnded )
				return;
			intermission = max( 1, level.survival_intermission - 3 );
			if ( level.coop_survival_endless && wave >= level.survival_wave_count )
				intermission = int( maps\mp\gametypes\_survival_endless::countdownTime( wave ) / 1000.0 );
			showWaveCountdown( wave + 1, intermission );
		}
	}

	level.survival_complete = true;
	codolprintln( "CoDOL survival: all waves cleared" );
	if ( !level.coop_survival_endless && getDvarInt( "scr_survival_unlimited_waves" ) == 0 )
		level thread maps\mp\gametypes\_survival_match::endMatch( true );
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
