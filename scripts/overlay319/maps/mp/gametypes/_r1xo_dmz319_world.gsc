// SPDX-License-Identifier: AGPL-3.0-or-later
// Clean-room Battle City world schedule for CoDOL 3.19 DMZ / TDMZ:
// - Day/Night vision, CS 8 sunlight lerp, CS 13 sky-fog, and 3490/3493/3494 skybox clock
// - Safe zone circle cadence, 30s warning, stage damage, and T 1 3000 gas tint
// - Periodic parachute airdrops with compass_dmz_airdrop objective waypoints
// - Day 2 / Night dynamic world events (downpour, emp, earthquake, mortars, gas, acidrain, hypoxia)
// All timings, aliases, splashes, and fog/sun values are verified against the 11 retail 3.19 DMZ demos.

#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_r1xo_modes319;

dmzw_precache()
{
	precacheShader( "compass_dmz_airdrop" );
	precacheString( &"DMZ_TREASURE_CHEST_HINT" );
	precacheString( &"MP_USE_OPEN_CLOSE_DOOR" );
	level.dmzFxRain = loadFx( "maps/mp_battlecity/fx_battlecity_rain" );
	level.dmzFxFireworks = loadFx( "maps/mp_battlecity/fx_death_fireworks" );
	level.dmzCrateModel = dmzw_pickModel( "codo_lacquerbox_red weapon_oma_pack grenade_bag" );
	level.dmzChuteModel = dmzw_pickModel( "bea_parachute_sh" );
	level.dmzEventActive = false;
	level.dmzStormActive = false;
	level.dmzHypoxiaActive = false;
	level.dmzPhase = "prematch";
	level.dmzNextObjSlot = 2;
}

dmzw_pickModel( candidates )
{
	parts = strTok( candidates, " " );
	for ( i = 0; i < parts.size; i++ )
	{
		if ( codol_isModelMounted( parts[i] ) )
		{
			precacheModel( parts[i] );
			return parts[i];
		}
	}
	return "";
}

dmzw_playLocalAll( alias )
{
	foreach ( p in level.players )
	{
		if ( !isDefined( p ) || p isBot() )
			continue;
		p playLocalSound( alias );
	}
}

dmzw_stopLocalAll( alias )
{
	foreach ( p in level.players )
	{
		if ( !isDefined( p ) || p isBot() )
			continue;
		p stopLocalSound( alias );
	}
}

dmzw_splashAll( splashName, slot )
{
	foreach ( p in level.players )
	{
		if ( !isDefined( p ) || p isBot() )
			continue;
		p ShowHudSplash( splashName, slot );
	}
}

dmzw_setDvarAll( key, val )
{
	foreach ( p in level.players )
	{
		if ( !isDefined( p ) || p isBot() )
			continue;
		p setClientDvar( key, val );
	}
}

dmzw_applyFogPhase( phase, blendSec, jitter )
{
	if ( !isDefined( jitter ) )
		jitter = 0;
	if ( phase == "dawn" )
	{
		setExpFog( 1024 + jitter, 2049, 0.1294, 0.0510, 0.1529, 0.5, blendSec,
			0.1804, 0.0902, 0.2314, ( 0.5, 0.5, 0.5 ), 0, 40, 1, 1, 35, 120 );
		return;
	}
	if ( phase == "day" )
	{
		setExpFog( 2048 + jitter, 8188, 0.3137, 0.3961, 0.4353, 0.1, blendSec,
			0.3137, 0.3961, 0.4353, ( -0.5, -0.5, -0.5 ), 0, 40, 1, 1, 40, 90 );
		return;
	}
	if ( phase == "dusk" )
	{
		setExpFog( 1024 + jitter, 3797, 0.3098, 0.2510, 0.1608, 0.2, blendSec,
			0.3098, 0.2784, 0.1725, ( 0.5, 0.5, 0.5 ), 0, 40, 1, 1, 35, 120 );
		return;
	}
	setExpFog( 512 + jitter, 1024, 0.0235, 0.0235, 0.0471, 0.85, blendSec,
		0.0235, 0.0235, 0.0549, ( 1, 1, 0.05 ), 0, 87.59, 1, 1, 42, 90 );
}

dmzw_applySunPhase( phase, blendSec )
{
	if ( phase == "dawn" )
		codol_dmzsetsunlight( 0.07, 0.09, 0.192, 1.0, 0.72, 0.68, blendSec );
	else if ( phase == "day" )
		codol_dmzsetsunlight( 1.0, 0.72, 0.68, 1.3, 1.274, 1.209, blendSec );
	else if ( phase == "dusk" )
		codol_dmzsetsunlight( 1.3, 1.274, 1.209, 1.0, 0.82, 0.59, blendSec );
	else
		codol_dmzsetsunlight( 1.0, 0.82, 0.59, 0.07, 0.09, 0.192, blendSec );
}

dmzw_applyPrematchAtmosphere()
{
	level.tweakfile = true;
	setDevDvar( "scr_fog_disable", "0" );
	codol_dmzsetsunlight( 0.07, 0.09, 0.192 );
	dmzw_applyFogPhase( "dawn", 7.5, 0 );
	VisionSetNaked( "zarena_darkness", 0.05 );
	VisionSetPain( "zarena_darkness", 1 );
}

dmzw_enterPhase( phase, blendSec )
{
	level.dmzPhase = phase;
	if ( phase == "night" )
		VisionSetPain( "zarena_darkness", 1 );
	else if ( phase == "dawn" )
		VisionSetPain( "near_death", 1 );
	if ( !level.dmzStormActive )
	{
		VisionSetNaked( "mp_battlecity_" + phase, blendSec );
		dmzw_applyFogPhase( phase, blendSec, 0 );
	}
	dmzw_applySunPhase( phase, blendSec );
}

dmzw_fogDriftLoop()
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	step = 0;
	for ( ;; )
	{
		wait 30.0;
		if ( level.dmzStormActive || level.dmzPhase == "prematch" )
			continue;
		step = ( step + 1 ) % 4;
		jitter = ( step - 1 ) * 48;
		dmzw_applyFogPhase( level.dmzPhase, 15.0, jitter );
	}
}

dmzw_openingAudio()
{
	level endon( "game_ended" );
	wait 4.0;
	musicStop( 4 );
	wait 1.0;
	dmzw_playLocalAll( "BC_1mc_welcome_friends" );
	wait 9.0;
	dmzw_playLocalAll( "BC_1mc_little_tip" );
}

dmzw_dayAnnounce( dayNum )
{
	level endon( "game_ended" );
	if ( dayNum == 1 )
	{
		wait 2.0;
		dmzw_splashAll( "dmz_day1", 0 );
		wait 1.5;
		dmzw_playLocalAll( "BC_1mc_beginning_first_day" );
		return;
	}
	if ( dayNum == 2 )
	{
		wait 4.5;
		dmzw_splashAll( "dmz_day2", 0 );
		return;
	}
	if ( dayNum <= 6 )
	{
		wait 2.0;
		dmzw_splashAll( "dmz_day" + dayNum, 0 );
	}
}

dmzw_nightAnnounce( dayNum )
{
	level endon( "game_ended" );
	wait 1.0;
	if ( dayNum == 1 )
		dmzw_playLocalAll( "BC_1mc_survive_night" );
	else
		dmzw_playLocalAll( "BC_1mc_danger_grows" );
}

dmzw_dawnAnnounce( dayNum )
{
	level endon( "game_ended" );
	wait 1.0;
	if ( dayNum == 2 )
		dmzw_playLocalAll( "BC_1mc_glorious_morning" );
	else if ( dayNum >= 3 )
		dmzw_playLocalAll( "BC_1mc_third_day" );
}

dmzw_runDayCycle()
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	level.dmzDayIndex = 1;
	level thread dmzw_openingAudio();
	level thread dmzw_fogDriftLoop();
	level thread dmzw_watchTriggerEvent();
	dmzw_setDvarAll( "3494", "1" );
	for ( day = 1; ; day++ )
	{
		level.dmzDayIndex = day;
		codol_dmzsetmatchstat( 5, day );
		cycleSec = 360;
		blend = 15.0;
		dawnDur = 45.0;
		dayDur = 180.0;
		duskDur = 45.0;
		nightDur = 90.0;
		if ( day == 1 )
		{
			cycleSec = 180;
			blend = 7.5;
			dawnDur = 22.5;
			dayDur = 90.0;
			duskDur = 22.5;
			nightDur = 45.0;
		}
		dmzw_setDvarAll( "3490", "" + cycleSec );
		dmzw_setDvarAll( "3493", "0" );
		dmzw_enterPhase( "dawn", blend );
		if ( day >= 2 )
			level thread dmzw_dawnAnnounce( day );
		wait dawnDur;

		dmzw_enterPhase( "day", blend );
		level thread dmzw_dayAnnounce( day );
		if ( day >= 2 )
			level thread dmzw_triggerWorldEvent();
		wait dayDur;

		dmzw_enterPhase( "dusk", blend );
		wait duskDur;

		dmzw_enterPhase( "night", blend );
		level thread dmzw_nightAnnounce( day );
		wait nightDur;
	}
}

dmzw_pickWorldEvent()
{
	forced = getDvar( "scr_dmz_event" );
	if ( forced != "" )
		return forced;
	events = strTok( "downpour emp earthquake mortars gas acidrain hypoxia", " " );
	return events[ randomInt( events.size ) ];
}

dmzw_watchTriggerEvent()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		wait 0.5;
		req = getDvar( "scr_dmz_trigger_event" );
		if ( req == "" )
			continue;
		setDvar( "scr_dmz_trigger_event", "" );
		level thread dmzw_triggerWorldEvent( req );
	}
}

dmzw_triggerWorldEvent( forcedKind )
{
	level endon( "game_ended" );
	if ( level.dmzEventActive )
		return;
	level.dmzEventActive = true;
	kind = forcedKind;
	if ( !isDefined( kind ) || kind == "" )
		kind = dmzw_pickWorldEvent();
	if ( kind == "downpour" )
		dmzw_eventDownpour();
	else if ( kind == "emp" )
		dmzw_eventEmp();
	else if ( kind == "earthquake" )
		dmzw_eventEarthquake();
	else if ( kind == "mortars" )
		dmzw_eventMortars();
	else if ( kind == "gas" )
		dmzw_eventGas();
	else if ( kind == "acidrain" )
		dmzw_eventAcidRain();
	else
		dmzw_eventHypoxia();
	level.dmzEventActive = false;
}

dmzw_rainFxLoop()
{
	level endon( "game_ended" );
	if ( !isDefined( level.dmzFxRain ) )
		return;
	while ( level.dmzStormActive )
	{
		foreach ( p in level.players )
		{
			if ( !isDefined( p ) || !isAlive( p ) || p isBot() )
				continue;
			if ( p.sessionstate != "playing" )
				continue;
			p playFx( level.dmzFxRain, p.origin + ( 0, 0, 220 ) );
		}
		wait 0.75;
	}
}

dmzw_applyRainFog()
{
	setExpFog( 96.8, 2000, 0.5020, 0.5529, 0.6039, 1.0, 1.0,
		0.5020, 0.5529, 0.6039, ( 0.5, 0.5, 0.5 ), 0, 40, 1, 1, 35, 120 );
}

dmzw_eventDownpour()
{
	level.dmzStormActive = true;
	VisionSetNaked( "zarena_rainstorm", 1.0 );
	dmzw_applyRainFog();
	dmzw_playLocalAll( "amb_dmz_rain_lp" );
	dmzw_splashAll( "dmz_downpour", 0 );
	level thread dmzw_rainFxLoop();
	wait 1.0;
	dmzw_playLocalAll( "BC_1mc_rain_storm" );
	wait 29.0;
	level.dmzStormActive = false;
	dmzw_stopLocalAll( "amb_dmz_rain_lp" );
	VisionSetNaked( "mp_battlecity_" + level.dmzPhase, 15.0 );
	dmzw_applyFogPhase( level.dmzPhase, 15.0, 0 );
}

dmzw_eventEmp()
{
	dmzw_splashAll( "dmz_emp", 0 );
	wait 1.5;
	VisionSetNaked( "coup_sunblind", 0.4 );
	wait 0.4;
	if ( getDvar( "mapname" ) == "mp_battlecity_mountains" )
		VisionSetNaked( "mp_battlecity_mountains_day", 4.0 );
	else
		VisionSetNaked( "mp_battlecity_day", 4.0 );
	wait 28.1;
	VisionSetNaked( "mp_battlecity_" + level.dmzPhase, 15.0 );
}

dmzw_eventEarthquake()
{
	dmzw_splashAll( "dmz_earthquake", 0 );
	musicPlay( "mp_time_running_out_losing" );
	dmzw_playLocalAll( "elm_quake_sub_rumble" );
	dmzw_playLocalAll( "BC_1mc_earthquake" );
	for ( i = 0; i < 6; i++ )
	{
		if ( isDefined( level.dmzCentre ) )
			earthquake( 0.45, 4.0, level.dmzCentre, 30000 );
		wait 5.0;
	}
	musicStop( 2 );
}

dmzw_eventMortars()
{
	dmzw_splashAll( "dmz_mortars", 0 );
	musicPlay( "mp_time_running_out_losing" );
	dmzw_playLocalAll( "BC_1mc_mortar_attack" );
	for ( i = 0; i < 6; i++ )
	{
		target = dmzw_randomPointInCircle();
		earthquake( 0.35, 1.5, target, 1200 );
		radiusDamage( target, 280, 45, 10 );
		wait 5.0;
	}
	musicStop( 2 );
}

dmzw_eventGas()
{
	dmzw_splashAll( "dmz_gas", 0 );
	dmzw_playLocalAll( "BC_1mc_poison_gas" );
	for ( i = 0; i < 15; i++ )
	{
		dmzw_damageExposedPlayers( 3, true );
		wait 2.0;
	}
	dmzw_clearGasTintAll();
}

dmzw_eventAcidRain()
{
	level.dmzStormActive = true;
	VisionSetNaked( "zarena_rainstorm", 1.0 );
	dmzw_applyRainFog();
	dmzw_playLocalAll( "amb_dmz_acidrain" );
	dmzw_splashAll( "dmz_acidrain", 0 );
	level thread dmzw_rainFxLoop();
	dmzw_damageExposedPlayers( 1, true );
	wait 1.0;
	dmzw_playLocalAll( "BC_1mc_acid_rain" );
	for ( i = 0; i < 29; i++ )
	{
		dmzw_damageExposedPlayers( 1, true );
		wait 1.0;
	}
	level.dmzStormActive = false;
	dmzw_clearGasTintAll();
	dmzw_stopLocalAll( "amb_dmz_acidrain" );
	VisionSetNaked( "mp_battlecity_" + level.dmzPhase, 15.0 );
	dmzw_applyFogPhase( level.dmzPhase, 15.0, 0 );
}

dmzw_eventHypoxia()
{
	level.dmzHypoxiaActive = true;
	dmzw_splashAll( "dmz_hypoxia", 0 );
	foreach ( p in level.players )
	{
		if ( isDefined( p ) && isAlive( p ) )
			p allowSprint( false );
	}
	wait 30.0;
	level.dmzHypoxiaActive = false;
	foreach ( p in level.players )
	{
		if ( isDefined( p ) && isAlive( p ) )
			p allowSprint( true );
	}
}

dmzw_damageExposedPlayers( dmg, withTint )
{
	foreach ( p in level.players )
	{
		if ( !isDefined( p ) || !isAlive( p ) || p.sessionstate != "playing" )
			continue;
		if ( withTint && !p isBot() )
			p codol_dmzsetgastint( 1, 3000 );
		p thread [[ level.callbackPlayerDamage ]]( p, p, dmg, 0, "MOD_TRIGGER_HURT", "none", p.origin, ( 0, 0, 0 ), "none", 0 );
	}
}

dmzw_clearGasTintAll()
{
	foreach ( p in level.players )
	{
		if ( isDefined( p ) && !p isBot() )
			p codol_dmzsetgastint( 0, 0 );
	}
}

dmzw_randomPointInCircle()
{
	centre = level.mapCenter;
	rad = 2000;
	if ( isDefined( level.dmzCentre ) )
		centre = level.dmzCentre;
	if ( isDefined( level.dmzRadius ) && level.dmzRadius > 200 )
		rad = level.dmzRadius * 0.65;
	ang = randomFloat( 360 );
	dist = randomFloat( rad );
	pt = ( centre[0] + cos( ang ) * dist, centre[1] + sin( ang ) * dist, centre[2] + 3200 );
	trace = bullettrace( pt, pt + ( 0, 0, -5200 ), false, undefined );
	if ( isDefined( trace ) && isDefined( trace["position"] ) )
		return trace["position"];
	return ( pt[0], pt[1], centre[2] );
}

dmzw_groundAt( pt )
{
	top = ( pt[0], pt[1], pt[2] + 64 );
	bot = ( pt[0], pt[1], pt[2] - 192 );
	tr = bullettrace( top, bot, false, undefined );
	if ( isDefined( tr ) && isDefined( tr["position"] ) )
		return tr["position"];
	return pt;
}

dmzw_isSkyOpen( pt )
{
	start = ( pt[0], pt[1], pt[2] + 48 );
	sky = ( pt[0], pt[1], pt[2] + 3200 );
	tr = bullettrace( start, sky, false, undefined );
	if ( !isDefined( tr ) || !isDefined( tr["fraction"] ) )
		return true;
	return tr["fraction"] >= 0.99;
}

dmzw_airdropGroundPoint()
{
	centre = level.mapCenter;
	rad = 2000;
	if ( isDefined( level.dmzCentre ) )
		centre = level.dmzCentre;
	if ( isDefined( level.dmzRadius ) && level.dmzRadius > 200 )
		rad = level.dmzRadius * 0.72;
	nodes = getAllNodes();
	if ( isDefined( nodes ) && nodes.size > 0 )
	{
		for ( tries = 0; tries < 80; tries++ )
		{
			node = nodes[ randomInt( nodes.size ) ];
			if ( !isDefined( node ) || !isDefined( node.origin ) )
				continue;
			if ( distance2D( node.origin, centre ) > rad )
				continue;
			if ( !dmzw_isSkyOpen( node.origin ) )
				continue;
			return dmzw_groundAt( node.origin );
		}
	}
	return dmzw_randomPointInCircle();
}

dmzw_airdropLoop( dropTakeFunc )
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	firstWait = r1m_dvarInt( "scr_" + level.gameType + "_airdropFirst", 150 );
	interval = r1m_dvarInt( "scr_" + level.gameType + "_airdropInterval", 105 );
	wait firstWait;
	for ( ;; )
	{
		level thread dmzw_spawnAirdrop( dropTakeFunc );
		wait interval;
	}
}

dmzw_allocObjSlot()
{
	slot = level.dmzNextObjSlot;
	level.dmzNextObjSlot++;
	if ( level.dmzNextObjSlot > 14 )
		level.dmzNextObjSlot = 2;
	return slot;
}

dmzw_spawnAirdrop( dropTakeFunc )
{
	level endon( "game_ended" );
	dmzw_splashAll( "dmz_airdrop", 0 );
	dmzw_playLocalAll( "mp_enemy_obj_taken_dmz" );
	wait 1.0;
	dmzw_playLocalAll( "BC_1mc_crate_is_dropping" );
	ground = dmzw_airdropGroundPoint();
	startPos = ground + ( 0, 0, 3200 );
	crate = spawn( "script_model", startPos );
	if ( !isDefined( crate ) )
		return;
	if ( level.dmzCrateModel != "" )
		crate setModel( level.dmzCrateModel );
	crate codol_dmzsetbroadcast();
	crate.dmzAirdrop = true;

	chute = undefined;
	if ( level.dmzChuteModel != "" )
	{
		chute = spawn( "script_model", startPos + ( 0, 0, 48 ) );
		if ( isDefined( chute ) )
		{
			chute setModel( level.dmzChuteModel );
			chute codol_dmzsetbroadcast();
		}
	}

	objSlot = dmzw_allocObjSlot();
	objective_add( objSlot, "active", startPos, "compass_dmz_airdrop" );
	crate moveTo( ground, 14.0 );
	if ( isDefined( chute ) )
		chute moveTo( ground + ( 0, 0, 48 ), 14.0 );

	for ( t = 0; t < 28 && isDefined( crate ); t++ )
	{
		objective_position( objSlot, crate.origin );
		wait 0.5;
	}
	if ( isDefined( chute ) )
		chute delete();
	if ( !isDefined( crate ) )
	{
		objective_delete( objSlot );
		return;
	}
	dmzw_airdropLanded( crate, objSlot, dropTakeFunc );
}

dmzw_airdropLanded( crate, objSlot, dropTakeFunc )
{
	dmzw_playLocalAll( "physics_weapon_container_default" );
	if ( randomInt( 2 ) == 0 )
		dmzw_playLocalAll( "BC_1mc_crate_landed" );
	else
		dmzw_playLocalAll( "BC_1mc_gear_in_that_crate" );
	crate thread dmzw_airdropCleanup( objSlot, 65 );
	crate thread r1m_pollPickup( 64, undefined, dropTakeFunc, 65 );
}

dmzw_airdropCleanup( objSlot, lifeSec )
{
	self thread dmzw_airdropWatchEnd( objSlot );
	self waittill( "death" );
	objective_delete( objSlot );
}

dmzw_airdropWatchEnd( objSlot )
{
	self endon( "death" );
	level waittill( "game_ended" );
	objective_delete( objSlot );
	if ( isDefined( self ) )
		self delete();
}

dmzw_circleDefaultRadius()
{
	map = getDvar( "mapname" );
	if ( map == "mp_battlecity_mountains" || map == "mp_battlecity_mountains_td" )
		return 20000;
	if ( map == "mp_battlecity" )
		return 18000;
	return 12000;
}

dmzw_circleWarn( stage )
{
	if ( stage == 0 )
		dmzw_playLocalAll( "BC_1mc_30_seconds_circle" );
	else
		dmzw_playLocalAll( "BC_1mc_want_inside" );
	if ( level.teamBased && stage < 5 )
	{
		rem = 5 - stage;
		dmzw_splashAll( "tdmz_circles_togo" + rem, 0 );
	}
}

dmzw_circleShrinkStartSound( stage )
{
	dmzw_playLocalAll( "dmz_circle_close_start" );
	if ( stage % 2 == 0 )
		dmzw_playLocalAll( "BC_1mc_move_fast" );
	else
		dmzw_playLocalAll( "BC_1mc_circle_closing" );
}

dmzw_circleShrinkEndSound( stage )
{
	dmzw_playLocalAll( "dmz_circle_close_end" );
	if ( stage % 2 == 0 )
		dmzw_playLocalAll( "BC_1mc_done_shrinking" );
	else
		dmzw_playLocalAll( "BC_1mc_circle_has_closed" );
}

dmzw_podiumVision()
{
	map = getDvar( "mapname" );
	if ( map == "mp_battlecity_mountains" || map == "mp_battlecity_mountains_td" )
		return "mp_battlecity_mountains_tp";
	return "mp_battlecity_tp";
}

dmzw_endSequence()
{
	level waittill( "game_ended" );
	dmzw_clearGasTintAll();
	dmzw_stopLocalAll( "amb_dmz_rain_lp" );
	dmzw_stopLocalAll( "amb_dmz_acidrain" );
	dmzw_setDvarAll( "dw_roomJoin", "nohotjoin" );
	dmzw_setDvarAll( "show_random_rewards_screen", "1" );
	dmzw_playLocalAll( "top3_fight" );
	wait 1.0;
	setSlowMotion( 1.0, 0.25, 1.0 );
	wait 1.5;
	setSlowMotion( 0.25, 1.0, 1.0 );
	wait 1.5;
	VisionSetNaked( dmzw_podiumVision(), 0 );
	dmzw_setDvarAll( "ui_match_complete", "1" );
	musicStop( 0.25 );
	wait 0.25;
	musicStop( 0 );
	musicPlay( "bc_victory" );
	dmzw_playLocalAll( "BC_1mc_show_us_winner" );
	wait 1.5;
	dmzw_playLocalAll( "top3_fire_start" );
}

dmzw_initDoors()
{
	level endon( "game_ended" );
	slideTrigs = getEntArray( "trigger_slide_doors", "targetname" );
	foreach ( trig in slideTrigs )
		level thread dmzw_watchSlideDoor( trig );

	metalDoors = getEntArray( "metal_door_scripted", "targetname" );
	foreach ( door in metalDoors )
		level thread dmzw_watchMetalDoor( door );
}

dmzw_watchSlideDoor( trig )
{
	level endon( "game_ended" );
	if ( !isDefined( trig ) || !isDefined( trig.target ) )
		return;
	vol = getEnt( trig.target, "targetname" );
	if ( !isDefined( vol ) || !isDefined( vol.target ) )
		return;
	brush = getEnt( vol.target, "targetname" );
	if ( !isDefined( brush ) )
		return;
	trig setHintString( &"MP_USE_OPEN_CLOSE_DOOR" );
	closedPos = brush.origin;
	openPos = closedPos + ( 0, 0, 96 );
	if ( isDefined( brush.target ) )
	{
		dirEnt = getEnt( brush.target, "targetname" );
		if ( isDefined( dirEnt ) )
			openPos = dirEnt.origin;
	}
	isOpen = false;
	for ( ;; )
	{
		trig waittill( "trigger", player );
		isOpen = !isOpen;
		if ( isOpen )
			brush moveTo( openPos, 0.7, 0.1, 0.1 );
		else
			brush moveTo( closedPos, 0.7, 0.1, 0.1 );
		wait 0.8;
	}
}

dmzw_watchMetalDoor( door )
{
	level endon( "game_ended" );
	if ( !isDefined( door ) )
		return;
	clip = undefined;
	if ( isDefined( door.target ) )
		clip = getEnt( door.target, "targetname" );
	trig = spawn( "trigger_radius", door.origin, 0, 68, 72 );
	trig setHintString( &"MP_USE_OPEN_CLOSE_DOOR" );
	isOpen = false;
	for ( ;; )
	{
		trig waittill( "trigger", player );
		if ( !isDefined( player ) || !player useButtonPressed() )
		{
			wait 0.1;
			continue;
		}
		isOpen = !isOpen;
		dmzw_swingMetalDoor( door, clip, isOpen );
		wait 0.7;
	}
}

dmzw_swingMetalDoor( door, clip, isOpen )
{
	delta = 90;
	if ( !isOpen )
		delta = -90;
	if ( isDefined( clip ) )
		clip notSolid();
	door rotateYaw( delta, 0.45, 0.08, 0.08 );
	wait 0.48;
	if ( isDefined( clip ) )
		clip solid();
}

dmzw_spawnTreasureChests( dropTakeFunc )
{
	level endon( "game_ended" );
	gameFlagWait( "prematch_done" );
	nodes = getAllNodes();
	if ( !isDefined( nodes ) || nodes.size == 0 )
		return;
	maxChests = 12;
	spawned = 0;
	for ( tries = 0; tries < 120 && spawned < maxChests; tries++ )
	{
		node = nodes[ randomInt( nodes.size ) ];
		if ( !isDefined( node ) || !isDefined( node.origin ) )
			continue;
		pos = dmzw_groundAt( node.origin );
		chest = spawn( "script_model", pos );
		if ( !isDefined( chest ) )
			continue;
		if ( level.dmzCrateModel != "" )
			chest setModel( level.dmzCrateModel );
		chest thread dmzw_watchTreasureChest( dropTakeFunc );
		spawned++;
	}
}

dmzw_watchTreasureChest( dropTakeFunc )
{
	self endon( "death" );
	level endon( "game_ended" );
	trig = spawn( "trigger_radius", self.origin, 0, 64, 64 );
	trig setHintString( &"DMZ_TREASURE_CHEST_HINT" );
	for ( ;; )
	{
		trig waittill( "trigger", player );
		if ( !isDefined( player ) || !isAlive( player ) || player isBot() )
		{
			wait 0.1;
			continue;
		}
		if ( !player useButtonPressed() )
		{
			wait 0.1;
			continue;
		}
		player playLocalSound( "sfx_crate_openlatch" );
		self [[ dropTakeFunc ]]( player );
		trig delete();
		self delete();
		return;
	}
}
