// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	// Only initialize the original controllers sold at this terminal.
	level.killstreakFuncs = [];
	level.killstreakSetupFuncs = [];
	level.killstreakWeapons = [];
	level.killstreakRoundDelay = 0;
	level.helis = [];
	// Survival skips MP spawnlogic initialization. Enemy patrols read this
	// registry before the first sentry or SAM is placed.
	level.turrets = [];
	if ( !isDefined( level._effect ) )
		level._effect = [];
	if ( !isDefined( level.splitscreen ) )
		level.splitscreen = false;
	if ( !isDefined( level.gameType ) )
		level.gameType = "coop";
	if ( !isDefined( game["voice"] ) )
		game["voice"] = [];
	game["voice"]["allies"] = "UK_1mc_";
	game["voice"]["axis"] = "UK_1mc_";
	if ( !isDefined( game["dialog"] ) )
		game["dialog"] = [];
	game["dialog"]["sentry_destroyed"] = "sentry_destroyed";
	game["dialog"]["sentry_gone"] = "sentry_gone";
	game["thermal_vision"] = "thermal_mp";
	maps\mp\gametypes\_spawnlogic::setMapCenterForReflections();

	precacheString( &"MP_UNAVAILABLE_WHEN_EMP" );
	precacheString( &"MP_UNAVAILABLE_USING_TURRET" );
	precacheString( &"MP_UNAVILABLE_IN_LASTSTAND" );
	precacheString( &"SENTRY_CANNOT_PLACE" );
	precacheString( &"SENTRY_PLACE" );
	precacheString( &"SENTRY_PICKUP" );
	precacheShader( "white" );
	precacheShader( "hud_fofbox_hostile" );
	precacheShader( "hud_fofbox_hostile_vehicle" );
	maps\mp\_entityheadicons::init();
	maps\mp\killstreaks\_remotemissile::init();
	level.survival_missile_target_watch = ::watchMissileTargets;
	maps\mp\killstreaks\_mortar::init();
	maps\mp\killstreaks\_autosentry::init();
	level.survival_set_turret_minimap = ::setTurretMinimap;
	precacheShader( "compassping_sentry_friendly" );
	precacheShader( "compassping_sentry_friendlyfiring" );
	precacheShader( "compassping_turret_friendly" );

	level.survival_support_rewards = [];
	level.survival_support_slots = [];
	level.survival_support_hud = [];
	level.survival_support_icons = [];
	if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
		maps\mp\gametypes\_survival_plus_support::init();
	precacheShader( "specialty_bg_1" );
	// The shop lists Predator, mortar, SAM and sentry. The HUD shows those
	// as Predator (7), sentry (6), SAM (5) and mortar (4).
	slots = strTok( "4 5 2 3", " " );
	rows = strTok( "0 3 2 1", " " );
	for ( index = 96; index <= 99; index++ )
	{
		slot = int( slots[index - 96] );
		if ( !registerReward( index, slot ) )
			continue;
		hud = spawnStruct();
		hud.row = int( rows[index - 96] );
		hud.material = rewardIcon( index );
		level.survival_support_hud[slot] = hud;
	}
	if ( isDefined( level.coop_survival_plus ) && level.coop_survival_plus )
	{
		// Additional rewards occupy the top support slot while held. The
		// shared streak queue restores the previous reward after use.
		for ( index = 302; index <= 304; index++ )
			registerReward( index, 4 );
	}
}

registerReward( index, slot )
{
	name = tableLookup( "mp/kiosks.csv", 0, "" + index, 1 );
	weapon = maps\mp\killstreaks\_killstreaks::getKillstreakWeapon( name );
	if ( !isDefined( level.killstreakFuncs[name] ) || weapon == "" || weapon == "none" )
		return false;
	precacheItem( weapon );
	level.killstreakWeapons[weapon] = name;
	level.survival_support_rewards[index] = name;
	level.survival_support_slots[index] = slot;
	icon = tableLookup( "mp/kiosks.csv", 0, "" + index, 6 );
	precacheShader( icon );
	level.survival_support_icons[name] = icon;
	earnDialog = maps\mp\killstreaks\_killstreaks::getKillstreakDialog( name );
	if ( isDefined( earnDialog ) && earnDialog != "" && earnDialog != "null" && name != "juggernaut_kingpin" )
		game["dialog"][name] = earnDialog;
	else
		game["dialog"][name] = "null";
	useDialog = ""; // mp/killstreakTable.csv is not mounted in 3.19 coop_survival zones
	if ( isDefined( useDialog ) && useDialog != "" && useDialog != "null" && name != "juggernaut_kingpin" )
		game["dialog"]["allies_friendly_" + name + "_inbound"] = "use_" + useDialog;
	else
		game["dialog"]["allies_friendly_" + name + "_inbound"] = "null";
	game["dialog"]["allies_enemy_" + name + "_inbound"] = "null";
	return true;
}

rewardIcon( index )
{
	if ( !isDefined( level.survival_support_rewards[index] ) )
		return "compass_objpoint_ammo_friendly";
	return level.survival_support_icons[level.survival_support_rewards[index]];
}

setTurretMinimap( visible )
{
	if ( !visible )
	{
		self maps\mp\gametypes\_survival::removeRadar();
		return;
	}
	// The retail compass receives objective markers; the retained turret flag has no client alias.
	if ( self.sentryType == "sentry_minigun" )
	{
		icon = "compassping_sentry_friendly";
		if ( self isFiringTurret() )
			icon = "compassping_sentry_friendlyfiring";
	}
	else
		icon = "compassping_turret_friendly";

	if ( isDefined( self.survival_radar_slot ) )
	{
		marker = level.survival_radar[self.survival_radar_slot];
		if ( marker.icon != icon )
		{
			objective_icon( self.survival_radar_slot, icon );
			marker.icon = icon;
		}
		return;
	}

	self maps\mp\gametypes\_survival::addRadar( icon, true );
	if ( isDefined( self.survival_radar_slot ) )
		objective_team( self.survival_radar_slot, "allies" );
}

watchMissileTargets( rocket )
{
	self endon( "disconnect" );
	markers = [];
	useTag = codol_hasTag( rocket, "tag_origin" );
	while ( isDefined( rocket ) && !level.gameEnded && isDefined( self.usingRemote ) &&
		self maps\mp\gametypes\_survival_laststand::standing() )
	{
		camera = missileTargetCamera( rocket, useTag );
		candidates = [];
		foreach ( enemy in level.survival_live )
		{
			if ( !isDefined( enemy ) || !isAI( enemy ) || enemy.health <= 0 )
				continue;
			candidate = missileTargetInView( camera, enemy, false );
			if ( isDefined( candidate ) )
				candidates[enemy getEntityNumber()] = candidate;
		}
		foreach ( heli in level.helis )
		{
			if ( !isDefined( heli ) || heli.health <= 0 || !isDefined( heli.survival_type ) )
				continue;
			candidate = missileTargetInView( camera, heli, true );
			if ( isDefined( candidate ) )
				candidates[heli getEntityNumber()] = candidate;
		}

		selected = selectMissileTargets( candidates, self codolAvailableCurrentHudSlots( markers.size ) );
		retained = [];
		foreach ( number, marker in markers )
		{
			if ( isDefined( selected[number] ) && isDefined( marker.target ) && marker.target == selected[number].target )
				retained[number] = marker;
			else
				marker.icon destroy();
		}
		markers = retained;
		foreach ( number, candidate in selected )
		{
			if ( !isDefined( markers[number] ) )
			{
				marker = spawnStruct();
				marker.target = candidate.target;
				marker.icon = newClientHudElem( self );
				marker.icon.archived = false;
				marker.icon.color = ( 1, 0.15, 0.15 );
				if ( candidate.aircraft )
					marker.icon setShader( "hud_fofbox_hostile_vehicle", 40, 40 );
				else
					marker.icon setShader( "hud_fofbox_hostile", 12, 16 );
				// The world waypoint draws through the missile camera even when
				// the target itself falls outside the operator's ground PVS.
				marker.icon setWaypoint( false, false, false );
				markers[number] = marker;
			}
			marker = markers[number];
			marker.icon.x = candidate.position[0];
			marker.icon.y = candidate.position[1];
			marker.icon.z = candidate.position[2];
		}
		wait 0.05;
	}
	foreach ( marker in markers )
		marker.icon destroy();
}

missileTargetCamera( rocket, useTag )
{
	camera = spawnStruct();
	camera.origin = rocket.origin;
	angles = rocket.angles;
	if ( useTag )
	{
		camera.origin = rocket getTagOrigin( "tag_origin" );
		angles = rocket getTagAngles( "tag_origin" );
	}
	angles = rocket codolMissileViewAngles( angles );
	camera.forward = anglesToForward( angles );
	camera.right = anglesToRight( angles );
	camera.up = anglesToUp( angles );
	return camera;
}

missileTargetInView( camera, target, aircraft )
{
	position = target.origin;
	if ( !aircraft )
		position += ( 0, 0, 32 );
	delta = position - camera.origin;
	depth = vectorDot( delta, camera.forward );
	if ( depth <= 0 )
		return;

	x = vectorDot( delta, camera.right ) / depth;
	y = vectorDot( delta, camera.up ) / depth;
	// Build1649370 missile-camera dvar 432 defaults to 15 degrees.
	// The client uses tan(15 / 2) * 0.75 vertically, then applies the viewport aspect horizontally.
	if ( abs( x ) > 0.175537 || abs( y ) > 0.0987394 )
		return;

	candidate = spawnStruct();
	candidate.target = target;
	candidate.position = position;
	candidate.aircraft = aircraft;
	candidate.centerDistance = x * x + y * y;
	return candidate;
}

selectMissileTargets( candidates, slots )
{
	if ( candidates.size <= slots )
		return candidates;

	selected = [];
	for ( i = 0; i < slots; i++ )
	{
		best = undefined;
		bestNumber = -1;
		foreach ( number, candidate in candidates )
		{
			if ( isDefined( selected[number] ) )
				continue;
			if ( !isDefined( best ) || candidate.aircraft > best.aircraft ||
				( candidate.aircraft == best.aircraft &&
					( candidate.centerDistance < best.centerDistance ||
						( candidate.centerDistance == best.centerDistance && number < bestNumber ) ) ) )
			{
				best = candidate;
				bestNumber = number;
			}
		}
		selected[bestNumber] = best;
	}
	return selected;
}

playerReady()
{
	// Co-op spawns do not run the MP weapon bookkeeping used by the
	// controllers when they lower a gun and return to it after use.
	self.disabledWeapon = 0;
	self.disabledWeaponSwitch = 0;
	self.disabledOffhandWeapons = 0;
	self common_scripts\utility::resetUsability();
	self.team = self.sessionteam;
	if ( !isDefined( self.leaderDialogQueue ) )
	{
		self.leaderDialogQueue = [];
		self.leaderDialogActive = "";
		self.leaderDialogGroups = [];
		self.leaderDialogGroup = "";
	}
	if ( !isDefined( self.perks ) )
		self.perks = [];
	self thread watchHeldGun();
	if ( !isDefined( self.saved_actionSlotData ) )
	{
		// Same slot records that the multiplayer spawn gives _setActionSlot.
		self.saved_actionSlotData = [];
		for ( slot = 1; slot <= 5; slot++ )
		{
			self.saved_actionSlotData[slot] = spawnStruct();
			self.saved_actionSlotData[slot].type = "";
		}
	}
	if ( !isDefined( self.pers["killstreaks"] ) )
	{
		self.pers["killstreaks"] = [];
		self.pers["kID"] = 10;
		self.pers["kIDs_valid"] = [];
	}
	self.pers["deaths"] = self.deaths;
	self thread maps\mp\killstreaks\_killstreaks::killstreakUseWaiter();
	self refresh();
}

watchHeldGun()
{
	self notify( "survival_support_watch_gun" );
	self endon( "survival_support_watch_gun" );
	self endon( "disconnect" );
	self.saved_lastWeapon = self getCurrentWeapon();
	while ( true )
	{
		self waittill( "weapon_change", weapon );
		if ( weapon != "none" && !isDefined( level.killstreakWeapons[weapon] ) )
			self.saved_lastWeapon = weapon;
	}
}

refresh()
{
	self maps\mp\killstreaks\_killstreaks::giveOwnedKillstreakItem( true );
}

owns( index )
{
	if ( !isDefined( level.survival_support_rewards[index] ) || !isDefined( self.pers["killstreaks"] ) )
		return false;
	name = level.survival_support_rewards[index];
	foreach ( reward in self.pers["killstreaks"] )
		if ( reward.streakName == name )
			return true;
	return false;
}

grant( index )
{
	if ( !self maps\mp\gametypes\_survival_laststand::standing() ||
		!isDefined( level.survival_support_rewards[index] ) || self owns( index ) )
		return false;
	name = level.survival_support_rewards[index];
	weapon = maps\mp\killstreaks\_killstreaks::getKillstreakWeapon( name );
	self maps\mp\killstreaks\_killstreaks::giveKillstreakWeapon( weapon );
	if ( !self hasWeapon( weapon ) )
		return false;
	self maps\mp\killstreaks\_killstreaks::giveKillstreak( name, false, false, self, level.survival_support_slots[index] );
	if ( !self.isbot && isDefined( game["dialog"][name] ) && !isSubStr( game["dialog"][name], "null" ) )
		self maps\mp\_utility::leaderDialogOnPlayer( name, "killstreak_earned" );
	return true;
}
