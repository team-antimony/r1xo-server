// Clean-room Tower Defence (td) core mode logic for r1xo-server 3.19.
// Reads retail 3.19 common_gametype_td CSVs (td_base_config, tdbasearea,
// tddaynightcycle, tdturrets, tdzombiewaves, td_zombie_stats) and authored
// td_addon_mp_battlecity_mountains_td base/wave-spawner structs.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\utility;
#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;

mainDelegator()
{
	if ( getDvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 0, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 50000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onPlayerKilled = ::onPlayerKilled;
	level.onTimeLimit = ::onTimeLimit;
}

precacheActor( bodyModel, headModel )
{
	if ( isDefined( bodyModel ) && bodyModel != "" && codol_isModelMounted( bodyModel ) )
		precacheModel( bodyModel );
	if ( isDefined( headModel ) && headModel != "" && codol_isModelMounted( headModel ) )
		precacheModel( headModel );
}

setupActor( bodyModel, headModel, baseHealth )
{
	self.type = "td_zombie";
	self.team = "axis";
	if ( !isDefined( baseHealth ) || baseHealth < 50 )
		baseHealth = 200;
	self.health = baseHealth;
	self.maxhealth = baseHealth;
	self.meleeattackdist = 72;
	self.weapon = "";
	self.primaryweapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeweapon = "";
	self.grenadeammo = 0;
	self.voice = "american";

	if ( isDefined( bodyModel ) && bodyModel != "" && codol_isModelMounted( bodyModel ) )
		self setModel( bodyModel );
	else if ( codol_isModelMounted( "zombie_zod_male_fullbody" ) )
		self setModel( "zombie_zod_male_fullbody" );
	else if ( codol_isModelMounted( "c_zom_human_worker_body" ) )
		self setModel( "c_zom_human_worker_body" );

	if ( isDefined( headModel ) && headModel != "" && codol_isModelMounted( headModel ) )
		self attach( headModel, "", true );
}

onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game[ "switchedsides" ] ) )
		game[ "switchedsides" ] = false;

	setObjectiveText( "allies", &"OBJECTIVES_WAR" );
	setObjectiveText( "axis", &"OBJECTIVES_WAR" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_WAR_SCORE" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_WAR_SCORE" );
	setObjectiveHintText( "allies", &"OBJECTIVES_WAR_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_WAR_HINT" );

	level.r1xo_td_active = true;
	level.r1xo_td_zombies = [];
	level.r1xo_td_pads = [];
	level.r1xo_td_day = 1;
	level.r1xo_td_phase = "day";
	level.r1xo_td_phase_left = 30;
	level.r1xo_td_zombies_left = 0;
	level.r1xo_td_ended = false;

	loadConfigTables();
	selectBaseOrigin();
	setupSpawnBounds();
	precacheAssets();
	spawnBaseCore();
	spawnTurretPads();

	allowed = [];
	allowed[ allowed.size ] = "td";
	maps\mp\gametypes\_gameobjects::main( allowed );

	level thread onPlayerConnect();
	level thread runDayNightLoop();
}

loadConfigTables()
{
	cfgHp = int( tableLookupByRow( "mp/td_base_config.csv", 0, 0 ) );
	if ( cfgHp < 500 )
		cfgHp = 6500;
	cfgCash = int( tableLookupByRow( "mp/td_base_config.csv", 0, 3 ) );
	if ( cfgCash < 100 )
		cfgCash = 1000;

	level.r1xo_td_core_maxhp = cfgHp;
	level.r1xo_td_core_hp = cfgHp;
	level.r1xo_td_start_cash = cfgCash;

	totalDays = getDvarInt( "scr_td_days" );
	if ( totalDays < 1 || totalDays > 7 )
		totalDays = 7;
	level.r1xo_td_total_days = totalDays;

	level.r1xo_td_turrets = [];
	for ( tier = 0; tier < 5; tier++ )
	{
		entry = spawnStruct();
		entry.id = int( tableLookupByRow( "mp/tdturrets.csv", tier, 0 ) );
		entry.model = tableLookupByRow( "mp/tdturrets.csv", tier, 2 );
		entry.cost = int( tableLookupByRow( "mp/tdturrets.csv", tier, 6 ) );
		entry.dmg = int( tableLookupByRow( "mp/tdturrets.csv", tier, 7 ) );
		entry.rate = float( tableLookupByRow( "mp/tdturrets.csv", tier, 9 ) );
		if ( !isDefined( entry.model ) || entry.model == "" || !codol_isModelMounted( entry.model ) )
			entry.model = "sentry_minigun";
		if ( entry.cost < 100 )
			entry.cost = 500 + tier * 150;
		if ( entry.dmg < 10 )
			entry.dmg = 25 + tier * 10;
		if ( entry.rate <= 0.05 )
			entry.rate = 0.2;
		level.r1xo_td_turrets[ tier ] = entry;
	}
}

precacheAssets()
{
	precacheShader( "white" );
	precacheModel( "tag_origin" );
	if ( codol_isModelMounted( "com_plasticcase_beige_big" ) )
		precacheModel( "com_plasticcase_beige_big" );
	if ( codol_isModelMounted( "sentry_minigun" ) )
		precacheModel( "sentry_minigun" );
	if ( codol_isModelMounted( "sentry_minigun_destroyed" ) )
		precacheModel( "sentry_minigun_destroyed" );
	for ( i = 0; i < level.r1xo_td_turrets.size; i++ )
	{
		m = level.r1xo_td_turrets[ i ].model;
		if ( isDefined( m ) && m != "" && codol_isModelMounted( m ) )
			precacheModel( m );
	}
}

findStructByNoteworthy( token, substr )
{
	if ( !isDefined( level.struct ) )
		return undefined;
	for ( i = 0; i < level.struct.size; i++ )
	{
		s = level.struct[ i ];
		if ( !isDefined( s.script_noteworthy ) )
			continue;
		if ( substr && isSubStr( s.script_noteworthy, token ) )
			return s.origin;
		if ( !substr && s.script_noteworthy == token )
			return s.origin;
	}
	return undefined;
}

selectBaseOrigin()
{
	preferred = tableLookupByRow( "mp/tdbasearea.csv", 0, 0 );
	if ( !isDefined( preferred ) || preferred == "" )
		preferred = "base_origin_5";

	baseOrigin = findStructByNoteworthy( preferred, false );
	if ( !isDefined( baseOrigin ) )
		baseOrigin = findStructByNoteworthy( "base_origin_", true );
	if ( !isDefined( baseOrigin ) )
	{
		spawns = getEntArray( "mp_tdm_spawn_allies_start", "classname" );
		if ( spawns.size > 0 )
			baseOrigin = spawns[ 0 ].origin;
		else
			baseOrigin = ( 0, 0, 128 );
	}
	level.r1xo_td_base_origin = groundSnap( baseOrigin );

	level.r1xo_td_wave_spawners = [];
	if ( !isDefined( level.struct ) )
		return;
	for ( i = 0; i < level.struct.size; i++ )
	{
		s = level.struct[ i ];
		if ( isDefined( s.targetname ) && isSubStr( s.targetname, "td_wave_spawner_" ) )
			level.r1xo_td_wave_spawners[ level.r1xo_td_wave_spawners.size ] = s;
	}
}

groundSnap( origin )
{
	trace = bulletTrace( origin + ( 0, 0, 96 ), origin - ( 0, 0, 512 ), false, undefined );
	if ( isDefined( trace ) && isDefined( trace[ "position" ] ) )
		return trace[ "position" ];
	return origin;
}

setupSpawnBounds()
{
	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_allies_start" );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_axis_start" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_tdm_spawn" );
	level.mapCenter = level.r1xo_td_base_origin;
	setMapCenter( level.mapCenter );
}

spawnBaseCore()
{
	core = spawn( "script_model", level.r1xo_td_base_origin );
	if ( codol_isModelMounted( "com_plasticcase_beige_big" ) )
		core setModel( "com_plasticcase_beige_big" );
	else
		core setModel( "tag_origin" );
	core.angles = ( 0, 0, 0 );
	level.r1xo_td_core = core;
}

spawnTurretPads()
{
	base = level.r1xo_td_base_origin;
	offsets = [];
	offsets[ 0 ] = ( 240, 0, 0 );
	offsets[ 1 ] = ( -240, 0, 0 );
	offsets[ 2 ] = ( 0, 240, 0 );
	offsets[ 3 ] = ( 0, -240, 0 );
	offsets[ 4 ] = ( 180, 180, 0 );
	offsets[ 5 ] = ( -180, -180, 0 );

	for ( i = 0; i < offsets.size; i++ )
	{
		pos = groundSnap( base + offsets[ i ] );
		pad = spawnStruct();
		pad.index = i;
		pad.origin = pos;
		pad.tier = 0;
		pad.owner = undefined;
		pad.ent = undefined;
		pad.next_fire = 0;
		level.r1xo_td_pads[ i ] = pad;
	}
}

getSpawnPoint()
{
	idx = self getEntityNumber();
	angle = ( idx % 8 ) * 45;
	offset = ( cos( angle ) * 140, sin( angle ) * 140, 24 );
	pt = spawnStruct();
	pt.origin = groundSnap( level.r1xo_td_base_origin + offset ) + ( 0, 0, 8 );
	pt.angles = vectorToAngles( level.r1xo_td_base_origin - pt.origin );
	return pt;
}

onPlayerConnect()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player.r1xo_td_cash = level.r1xo_td_start_cash;
		player.r1xo_td_kills = 0;
		player thread onPlayerSpawned();
		player thread createPlayerHud();
		player thread watchInteractInput();
		player thread cleanupOnDisconnect();
	}
}

onPlayerSpawned()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "spawned_player" );
		if ( !isDefined( self.r1xo_td_cash ) )
			self.r1xo_td_cash = level.r1xo_td_start_cash;
		self updatePlayerHud();
	}
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration )
{
}

onTimeLimit()
{
	if ( !level.r1xo_td_ended )
		endTdMatch( true );
}

makeHudLine( y, fontName, scale, color, label, initVal )
{
	elem = newClientHudElem( self );
	elem.alignX = "left";
	elem.alignY = "top";
	elem.horzAlign = "left";
	elem.vertAlign = "top";
	elem.x = 18;
	elem.y = y;
	elem.font = fontName;
	elem.fontScale = scale;
	elem.color = color;
	elem.label = label;
	elem setValue( initVal );
	return elem;
}

createPlayerHud()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	if ( isDefined( self.isbot ) && self.isbot )
		return;

	wait( 0.25 );
	if ( !isDefined( self ) )
		return;

	self.r1xo_td_hud_day = self makeHudLine( 148, "objective", 1.4, ( 1.0, 0.92, 0.65 ), &"TD DAY: ", level.r1xo_td_day );
	self.r1xo_td_hud_hp = self makeHudLine( 168, "default", 1.3, ( 0.45, 0.95, 0.55 ), &"BASE HP: ", level.r1xo_td_core_hp );
	self.r1xo_td_hud_cash = self makeHudLine( 186, "default", 1.3, ( 1.0, 0.85, 0.25 ), &"CREDITS: $", self.r1xo_td_cash );
	self.r1xo_td_hud_timer = self makeHudLine( 204, "default", 1.2, ( 0.85, 0.9, 1.0 ), &"TIME LEFT: ", level.r1xo_td_phase_left );

	self thread hudRefreshLoop();
}

hudRefreshLoop()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self updatePlayerHud();
		wait( 0.5 );
	}
}

updatePlayerHud()
{
	if ( isDefined( self.r1xo_td_hud_day ) )
		self.r1xo_td_hud_day setValue( level.r1xo_td_day );
	if ( isDefined( self.r1xo_td_hud_hp ) )
		self.r1xo_td_hud_hp setValue( int( max( 0, level.r1xo_td_core_hp ) ) );
	if ( isDefined( self.r1xo_td_hud_cash ) )
		self.r1xo_td_hud_cash setValue( self.r1xo_td_cash );
	if ( isDefined( self.r1xo_td_hud_timer ) )
		self.r1xo_td_hud_timer setValue( int( max( 0, level.r1xo_td_phase_left ) ) );
}

destroyPlayerHud()
{
	if ( isDefined( self.r1xo_td_hud_day ) )
	{
		self.r1xo_td_hud_day destroy();
		self.r1xo_td_hud_day = undefined;
	}
	if ( isDefined( self.r1xo_td_hud_hp ) )
	{
		self.r1xo_td_hud_hp destroy();
		self.r1xo_td_hud_hp = undefined;
	}
	if ( isDefined( self.r1xo_td_hud_cash ) )
	{
		self.r1xo_td_hud_cash destroy();
		self.r1xo_td_hud_cash = undefined;
	}
	if ( isDefined( self.r1xo_td_hud_timer ) )
	{
		self.r1xo_td_hud_timer destroy();
		self.r1xo_td_hud_timer = undefined;
	}
}

cleanupOnDisconnect()
{
	self waittill( "disconnect" );
	self destroyPlayerHud();
}

watchInteractInput()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	if ( isDefined( self.isbot ) && self.isbot )
		return;

	wasHeld = false;
	for ( ;; )
	{
		wait( 0.1 );
		if ( !isAlive( self ) || self.sessionstate != "playing" )
		{
			wasHeld = false;
			continue;
		}
		held = self useButtonPressed();
		if ( held && !wasHeld )
			self tryContextAction();
		wasHeld = held;
	}
}

tryContextAction()
{
	// 1. Base Core repair when standing next to core
	if ( distance( self.origin, level.r1xo_td_base_origin ) <= 115 )
	{
		if ( level.r1xo_td_core_hp < level.r1xo_td_core_maxhp && self.r1xo_td_cash >= 300 )
		{
			self.r1xo_td_cash -= 300;
			level.r1xo_td_core_hp = int( min( level.r1xo_td_core_maxhp, level.r1xo_td_core_hp + 750 ) );
			self iprintln( "Base Core repaired (+750 HP) for $300." );
			self updatePlayerHud();
		}
		return;
	}

	// 2. Nearest turret pad within 115 units: build or upgrade
	bestPad = undefined;
	bestDist = 115;
	for ( i = 0; i < level.r1xo_td_pads.size; i++ )
	{
		pad = level.r1xo_td_pads[ i ];
		d = distance( self.origin, pad.origin );
		if ( d < bestDist )
		{
			bestDist = d;
			bestPad = pad;
		}
	}
	if ( !isDefined( bestPad ) )
		return;

	nextTier = bestPad.tier;
	if ( nextTier >= level.r1xo_td_turrets.size )
	{
		self iprintln( "Turret is already at max tier." );
		return;
	}
	spec = level.r1xo_td_turrets[ nextTier ];
	if ( self.r1xo_td_cash < spec.cost )
	{
		self iprintln( "Need $" + spec.cost + " to build/upgrade turret." );
		return;
	}
	self.r1xo_td_cash -= spec.cost;
	deployOrUpgradeTurret( bestPad, self, nextTier + 1, spec );
	self iprintln( "Turret Pad #" + ( bestPad.index + 1 ) + " upgraded to Tier " + bestPad.tier + " ($" + spec.cost + ")." );
	self updatePlayerHud();
}

deployOrUpgradeTurret( pad, owner, newTier, spec )
{
	pad.tier = newTier;
	pad.owner = owner;
	if ( !isDefined( pad.ent ) )
	{
		turret = spawn( "script_model", pad.origin + ( 0, 0, 4 ) );
		turret.angles = vectorToAngles( pad.origin - level.r1xo_td_base_origin );
		pad.ent = turret;
		pad thread turretThinkLoop();
	}
	pad.ent setModel( spec.model );
	pad.dmg = spec.dmg;
	pad.rate = spec.rate;
}

turretThinkLoop()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		if ( !isDefined( self.ent ) || self.tier <= 0 )
			return;
		target = findNearestZombie( self.origin, 1150 );
		if ( isDefined( target ) )
		{
			dir = ( target.origin + ( 0, 0, 44 ) ) - ( self.origin + ( 0, 0, 40 ) );
			self.ent.angles = vectorToAngles( dir );
			attacker = self.owner;
			if ( !isDefined( attacker ) )
				attacker = self.ent;
			dmg = self.dmg;
			if ( !isDefined( dmg ) || dmg < 10 )
				dmg = 25;
			target dodamage( dmg, self.origin + ( 0, 0, 40 ), attacker, self.ent, "MOD_RIFLE_BULLET" );
			wait( self.rate );
		}
		else
		{
			wait( 0.25 );
		}
	}
}

findNearestZombie( origin, maxRange )
{
	best = undefined;
	bestDistSq = maxRange * maxRange;
	for ( i = 0; i < level.r1xo_td_zombies.size; i++ )
	{
		z = level.r1xo_td_zombies[ i ];
		if ( !isDefined( z ) || z.health <= 0 )
			continue;
		dSq = distanceSquared( origin, z.origin );
		if ( dSq < bestDistSq )
		{
			bestDistSq = dSq;
			best = z;
		}
	}
	return best;
}

runSingleDay( day )
{
	rowIdx = day - 1;
	daySecs = getDvarInt( "scr_td_day_seconds" );
	if ( daySecs <= 0 )
	{
		daySecs = int( tableLookupByRow( "mp/tddaynightcycle.csv", rowIdx, 0 ) );
		if ( daySecs < 15 || daySecs > 60 )
			daySecs = 45;
	}
	nightSecs = getDvarInt( "scr_td_night_seconds" );
	if ( nightSecs <= 0 )
	{
		nightSecs = int( tableLookupByRow( "mp/tddaynightcycle.csv", rowIdx, 1 ) );
		if ( nightSecs < 20 )
			nightSecs = 90;
	}
	dayBonus = int( tableLookupByRow( "mp/tddaynightcycle.csv", rowIdx, 4 ) );
	if ( dayBonus < 100 )
		dayBonus = 500;

	level.r1xo_td_phase = "day";
	broadcastNotice( "Day " + day + "/" + level.r1xo_td_total_days + " — Prepare defenses! Press [F] near turret pads to build/upgrade." );
	if ( day > 1 )
		awardAllPlayers( dayBonus );

	for ( t = daySecs; t > 0 && !level.r1xo_td_ended; t-- )
	{
		level.r1xo_td_phase_left = t;
		wait( 1.0 );
	}
	if ( level.r1xo_td_ended )
		return;

	level.r1xo_td_phase = "night";
	waveQuota = 8 + day * 4;
	level.r1xo_td_zombies_left = waveQuota;
	broadcastNotice( "Night " + day + " — Zombie horde approaching the Base Core!" );
	level thread spawnNightWave( day, waveQuota );

	for ( t = nightSecs; t > 0 && !level.r1xo_td_ended; t-- )
	{
		level.r1xo_td_phase_left = t;
		pruneDeadZombies();
		if ( level.r1xo_td_zombies_left <= 0 && level.r1xo_td_zombies.size == 0 )
			break;
		wait( 1.0 );
	}
	clearWaveZombies();
}

runDayNightLoop()
{
	level endon( "game_ended" );
	wait( 1.5 );
	codolPrintLn( "CoDOL TD: initialized at " + level.r1xo_td_base_origin + " coreHP=" + level.r1xo_td_core_maxhp + " days=" + level.r1xo_td_total_days );

	for ( day = 1; day <= level.r1xo_td_total_days; day++ )
	{
		if ( level.r1xo_td_ended )
			return;
		level.r1xo_td_day = day;
		runSingleDay( day );
		if ( level.r1xo_td_core_hp <= 0 )
		{
			endTdMatch( false );
			return;
		}
	}

	endTdMatch( true );
}

spawnNightWave( day, quota )
{
	level endon( "game_ended" );
	spawned = 0;
	while ( spawned < quota && !level.r1xo_td_ended && level.r1xo_td_phase == "night" )
	{
		pruneDeadZombies();
		if ( level.r1xo_td_zombies.size < 14 )
		{
			z = spawnTdZombie( day, spawned );
			if ( isDefined( z ) )
				level.r1xo_td_zombies[ level.r1xo_td_zombies.size ] = z;
			spawned++;
			level.r1xo_td_zombies_left = int( max( 0, quota - spawned ) );
		}
		wait( 1.25 );
	}
}

pickWaveOrigin( index )
{
	base = level.r1xo_td_base_origin;
	if ( level.r1xo_td_wave_spawners.size > 0 )
	{
		// Prefer authored td_wave_spawner_* structs within 2600 units of the active base
		candidates = [];
		for ( i = 0; i < level.r1xo_td_wave_spawners.size; i++ )
		{
			s = level.r1xo_td_wave_spawners[ i ];
			if ( distance( s.origin, base ) <= 2600 )
				candidates[ candidates.size ] = s.origin;
		}
		if ( candidates.size > 0 )
			return groundSnap( candidates[ index % candidates.size ] );
	}
	angle = ( index % 8 ) * 45;
	ring = base + ( cos( angle ) * 1150, sin( angle ) * 1150, 32 );
	return groundSnap( ring );
}

spawnTdZombie( day, index )
{
	origin = pickWaveOrigin( index );
	spawner = findTdTemplateSpawner( index );
	if ( !isDefined( spawner ) )
		return undefined;

	spawner.origin = origin;
	spawner.angles = vectorToAngles( level.r1xo_td_base_origin - origin );
	actor = spawner spawnActor();
	if ( !isDefined( actor ) )
		return undefined;

	hp = 140 + day * 65;
	actor.health = hp;
	actor.maxhealth = hp;
	actor.r1xo_td_reward = 60 + day * 15;
	actor.r1xo_td_core_dps = 45 + day * 15;
	actor thread zombieAssaultLoop();
	actor thread zombieDeathWatch();
	return actor;
}

findTdTemplateSpawner( index )
{
	classnames = strTok( "actor_zombie_zod_male|actor_zombie_human_worker|actor_zombie_heavy02|actor_zombie_flaming_sprinter|actor_zombie_hazmat_smoke", "|" );
	for ( tries = 0; tries < classnames.size; tries++ )
	{
		cn = classnames[ ( index + tries ) % classnames.size ];
		ents = getEntArray( cn, "classname" );
		if ( ents.size > 0 )
			return ents[ 0 ];
	}
	return undefined;
}

zombieAssaultLoop()
{
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		if ( !isDefined( self ) || self.health <= 0 || level.r1xo_td_ended )
			return;
		self setGoalPos( level.r1xo_td_base_origin );
		self.goalradius = 64;
		if ( distance( self.origin, level.r1xo_td_base_origin ) <= 105 )
		{
			damageCore( self.r1xo_td_core_dps );
			wait( 1.2 );
		}
		else
		{
			wait( 0.5 );
		}
	}
}

zombieDeathWatch()
{
	self waittill( "death", attacker );
	if ( isDefined( attacker ) && isPlayer( attacker ) )
	{
		reward = 60;
		if ( isDefined( self.r1xo_td_reward ) )
			reward = self.r1xo_td_reward;
		if ( !isDefined( attacker.r1xo_td_cash ) )
			attacker.r1xo_td_cash = 0;
		attacker.r1xo_td_cash += reward;
		attacker.r1xo_td_kills++;
		attacker.score += reward;
		attacker updatePlayerHud();
	}
}

damageCore( amount )
{
	if ( level.r1xo_td_ended )
		return;
	level.r1xo_td_core_hp -= amount;
	if ( level.r1xo_td_core_hp <= 0 )
	{
		level.r1xo_td_core_hp = 0;
		endTdMatch( false );
	}
}

pruneDeadZombies()
{
	alive = [];
	for ( i = 0; i < level.r1xo_td_zombies.size; i++ )
	{
		z = level.r1xo_td_zombies[ i ];
		if ( isDefined( z ) && z.health > 0 )
			alive[ alive.size ] = z;
	}
	level.r1xo_td_zombies = alive;
}

clearWaveZombies()
{
	for ( i = 0; i < level.r1xo_td_zombies.size; i++ )
	{
		z = level.r1xo_td_zombies[ i ];
		if ( isDefined( z ) )
			z delete();
	}
	level.r1xo_td_zombies = [];
}

awardAllPlayers( amount )
{
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( isDefined( p ) && isDefined( p.r1xo_td_cash ) )
		{
			p.r1xo_td_cash += amount;
			p updatePlayerHud();
		}
	}
}

broadcastNotice( msg )
{
	codolPrintLn( "CoDOL TD: " + msg );
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( isDefined( p ) && ( !isDefined( p.isbot ) || !p.isbot ) )
			p iprintlnbold( msg );
	}
}

endTdMatch( victory )
{
	if ( level.r1xo_td_ended )
		return;
	level.r1xo_td_ended = true;
	clearWaveZombies();
	for ( i = 0; i < level.players.size; i++ )
	{
		if ( isDefined( level.players[ i ] ) )
			level.players[ i ] destroyPlayerHud();
	}
	if ( victory )
	{
		broadcastNotice( "Base Core defended! Tower Defence Victory!" );
		thread maps\mp\gametypes\_gamelogic::endGame( "allies", game[ "strings" ][ "score_limit_reached" ] );
	}
	else
	{
		broadcastNotice( "Base Core destroyed! Tower Defence Defeat!" );
		thread maps\mp\gametypes\_gamelogic::endGame( "axis", game[ "strings" ][ "score_limit_reached" ] );
	}
}
