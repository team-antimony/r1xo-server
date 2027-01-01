// Modified for r1xo-server (2026-12-31): remove P2 _survival_weapon_passives::hit call from coinDamage.
// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	maps\mp\gametypes\_survival_plus_enemies::init();
	level.survival_plus_radar = false;
	level.survival_plus_hack_terminals = getEntArray( "kiosk_locker", "targetname" );
	foreach ( terminal in getEntArray( "kiosk_killstreak", "targetname" ) )
		level.survival_plus_hack_terminals[level.survival_plus_hack_terminals.size] = terminal;

	level.survival_plus_wei = spots( "survival2_whereIsWeiHidingSpot", "script_noteworthy" );
	level.survival_plus_safes = spots( "safe_cracker", "targetname" );
	level.survival_plus_cutouts = spots( "popup_target_node", "targetname" );
	level.survival_plus_uploads = spots( "airdropBeacon", "targetname" );
	level.survival_plus_points = [];
	foreach ( group in level.survival_groups )
		level.survival_plus_points[level.survival_plus_points.size] = group.points[0].origin;

	precacheModel( "com_cellphone_off" );
	if ( codol_isModelMounted( "com_plasticcase_enemy" ) )
		precacheModel( "com_plasticcase_enemy" );
	if ( codol_isModelMounted( "codo_static_peleliu_filecabinet_metal" ) )
		precacheModel( "codo_static_peleliu_filecabinet_metal" );
	if ( codol_isModelMounted( "cha_acubasea_sc_sp" ) )
		precacheModel( "cha_acubasea_sc_sp" );
	precacheMpAnim( "surv_guest_wei_sleep_loop_01" );
	precacheShader( "compassping_enemy" );
	// Use the objective glyph mounted by common_gametype_survival for both markers.
	precacheShader( "icon_objective_onscreen" );
	precacheShader( "white" );
	precacheString( &"SURVIVAL_EVENTS_OBJECTIVE_COMPLETED" );
	precacheString( &"SURVIVAL_EVENTS_OBJECTIVE_FAILED" );
	precacheString( &"SURVIVAL_EVENTS_OBJECTIVES_TITLE" );
	precacheString( &"SURVIVAL_EVENTS_TARGETS_REMAINING" );
	precacheString( &"SURVIVAL_EVENTS_WAVE_TIME_REMAINING_POWER" );
	precacheString( &"SURVIVAL_EVENTS_WAVE_WHERES_WEI_EVENT_USETEXT" );
	precacheString( &"SURVIVAL_EVENTS_HOLD_TO_DISABLE_TARGET" );
	precacheString( &"SURVIVAL_EVENTS_DISABLING_TARGET" );
	precacheString( &"SURVIVAL_EVENTS_COOL_DOWN" );
	precacheString( &"SURVIVAL_EVENTS_MULTIPLIER" );
	precacheString( &"SURVIVAL_EVENTS_TIME_REMAINING" );
	level.survival_plus_event_names = [];
	names = level.survival_plus_event_names;
	names["launch"] = &"SURVIVAL_EVENTS_WAVE_TITLE_LAUNCH";
	names["skeetShoot"] = &"SURVIVAL_EVENTS_EVENT_TITLE_SKEET";
	names["jamPlayers"] = &"SURVIVAL_EVENTS_EMPJAM_TITLE";
	names["wheresWei"] = &"SURVIVAL_EVENTS_WAVE_TITLE_WHERES_WEI_EVENT";
	names["powerGrid"] = &"SURVIVAL_EVENTS_WAVE_TITLE_POWER";
	names["cutoutPopup"] = &"SURVIVAL_EVENTS_EVENT_TITLE_POPUP_TARGET";
	names["doubleKills"] = &"SURVIVAL_EVENTS_WAVE_TITLE_DOUBLE_KILLS";
	names["headHunter"] = &"SURVIVAL_EVENTS_WAVE_TITLE_HEAD_HUNTER";
	names["blingForBrains"] = &"SURVIVAL_EVENTS_WAVE_TITLE_BLING_FOR_BRAINS";
	names["cantGetAhead"] = &"SURVIVAL_EVENTS_WAVE_DESC_CANT_GET_AHEAD";
	names["cashPickup"] = &"SURVIVAL_EVENTS_WAVE_TITLE_CASH_PICKUP";
	names["supplyProtect"] = &"SURVIVAL_EVENTS_WAVE_TITLE_SUPPLY_PROTECT";
	names["intelHunt"] = &"SURVIVAL_EVENTS_WAVE_TITLE_INTEL_HUNT";
	names["radarReward"] = &"SURVIVAL_EVENTS_WAVE_DESC_RADAR_REWARD";
	names["safeCracker"] = &"SURVIVAL_EVENTS_WAVE_TITLE_SAFE_CRACKER";
	names["coinChase"] = &"SURVIVAL_EVENTS_WAVE_TITLE_COIN_CHASE";
	names["corruptedPower"] = &"SURVIVAL_EVENTS_WAVE_TITLE_CORRUPTION";
	level.survival_plus_event_names = names;
	foreach ( label in names )
		precacheString( label );
	descriptions = [];
	descriptions["supplyProtect"] = &"SURVIVAL_EVENTS_WAVE_DESC_SUPPLY_PROTECT";
	descriptions["corruptedPower"] = &"SURVIVAL_EVENTS_WAVE_DESC_CORRUPTION";
	descriptions["launch"] = &"SURVIVAL_EVENTS_WAVE_DESC_LAUNCH";
	descriptions["headHunter"] = &"SURVIVAL_EVENTS_WAVE_DESC_HEAD_HUNTER";
	descriptions["intelHunt"] = &"SURVIVAL_EVENTS_WAVE_DESC_INTEL_HUNT";
	descriptions["powerGrid"] = &"SURVIVAL_EVENTS_WAVE_DESC_POWER";
	descriptions["wheresWei"] = &"SURVIVAL_EVENTS_WAVE_DESC_WHERES_WEI_EVENT";
	descriptions["doubleKills"] = &"SURVIVAL_EVENTS_WAVE_DESC_DOUBLE_KILLS";
	level.survival_plus_descriptions = descriptions;
	foreach ( description in descriptions )
		precacheString( description );
	level thread cleanupOnEnd();
}

spots( name, field )
{
	positions = [];
	if ( field == "targetname" )
	{
		foreach ( node in getEntArray( name, field ) )
			positions[positions.size] = node.origin;
	}
	else
	{
		foreach ( node in getEntArray( "script_origin", "classname" ) )
			if ( isDefined( node.script_noteworthy ) && node.script_noteworthy == name )
				positions[positions.size] = node.origin;
	}
	if ( isDefined( level.struct ) )
		foreach ( node in level.struct )
		{
			fits = field == "targetname" && isDefined( node.targetname ) && node.targetname == name;
			if ( field == "script_noteworthy" && isDefined( node.script_noteworthy ) )
				fits = node.script_noteworthy == name;
			if ( fits )
				positions[positions.size] = node.origin;
		}
	return positions;
}

valid( event )
{
	if ( event == "wheresWei" )
		return level.survival_plus_wei.size > 0;
	if ( event == "powerGrid" || event == "launch" || event == "stopLaunch" || event == "intelHunt" )
		return level.survival_plus_points.size >= 5;
	if ( event == "supplyProtect" )
		return level.survival_plus_uploads.size > 0;
	if ( event == "safeCracker" )
		return level.survival_plus_safes.size > 0 && level.survival_plus_wei.size > 0;
	if ( event == "cutoutPopup" )
		return level.survival_plus_cutouts.size > 0;
	if ( event == "skeetShoot" )
		return level.survival_chopper_entries.size > 0;
	return isDefined( level.survival_plus_event_names[event] );
}

eventExpression( wave )
{
	if ( wave <= level.survival_wave_count )
		return tableLookup( maps\mp\gametypes\_survival::waveTable(), 0, "" + ( wave - 1 ), 10 );
	if ( wave % 4 == 0 )
		// All verified late objective rows share this weighted table syntax.
		return tableLookup( maps\mp\gametypes\_survival::waveTable(), 0, "19", 10 );
	return "";
}

pickEvent( expression )
{
	words = strTok( expression, " " );
	if ( words.size == 0 )
		return "";
	if ( words[0] == "$randomAll" )
	{
		pool = [];
		singles = strTok( "supplyProtect corruptedPower launch headHunter intelHunt powerGrid wheresWei doubleKills", " " );
		foreach ( event in singles )
			if ( valid( event ) )
				pool[pool.size] = event;
		if ( pool.size > 0 )
			return pool[randomInt( pool.size )];
		return "";
	}
	if ( words[0] != "$random" )
		return words[0];

	pool = [];
	total = 0;
	for ( i = 1; i < words.size; i++ )
	{
		pair = strTok( words[i], "-" );
		if ( pair.size != 2 )
			continue;
		events = strTok( pair[0], "|" );
		if ( events.size == 0 || !valid( events[0] ) )
			continue;
		weight = int( pair[1] );
		if ( weight <= 0 )
			continue;
		total += weight;
		entry = spawnStruct();
		entry.name = pair[0];
		entry.end = total;
		pool[pool.size] = entry;
	}
	if ( total == 0 )
		return "";
	draw = randomInt( total );
	foreach ( entry in pool )
		if ( draw < entry.end )
			return entry.name;
	return "";
}

waveStarted( wave )
{
	clearState();
	level.survival_plus_bling = false;
	level.survival_plus_headshot_off = false;
	chosen = pickEvent( eventExpression( wave ) );
	if ( chosen == "" )
		return;

	events = strTok( chosen, "|" );
	main = events[0];
	if ( main == "stopLaunch" )
		main = "launch";
	if ( !valid( main ) )
		return;
	state = spawnStruct();
	state.wave = wave;
	state.main = main;
	state.status = "active";
	state.progress = 0;
	state.required = 1;
	state.nodes = [];
	state.bonus = [];
	if ( main == "launch" )
	{
		state.success = "skeetShoot";
		state.failure = "jamPlayers";
	}
	else if ( main == "headHunter" )
		state.failure = "cantGetAhead";
	for ( i = 1; i < events.size; i++ )
	{
		part = events[i];
		if ( getSubStr( part, 0, 1 ) == ">" )
			state.success = getSubStr( part, 1, part.size );
		else if ( part == "jamPlayers" || part == "cantGetAhead" )
			state.failure = part;
		else if ( main == "launch" && part == "skeetShoot" )
			state.success = part;
		else if ( valid( part ) )
			state.bonus[state.bonus.size] = part;
	}
	level.survival_plus_event = state;
	broadcast( main, "survival_trial_start" );
	codolPrintLn( "CoDOL survival Plus: wave " + wave + " task " + chosen );

	switch ( main )
	{
	case "headHunter":
	case "doubleKills":
		state.required = 4 + maps\mp\gametypes\_survival_endless::wavePlayerCount();
		break;
	case "launch":
		state.deadline = getTime() + 30000;
		createTargets( state, level.survival_plus_points, min( 5, 3 + maps\mp\gametypes\_survival_endless::wavePlayerCount() ),
			"com_plasticcase_enemy", "disable" );
		break;
	case "powerGrid":
		state.deadline = getTime() + 60000;
		createTargets( state, level.survival_plus_points, 4, "com_plasticcase_enemy", "generator" );
		break;
	case "intelHunt":
		createTargets( state, level.survival_plus_points, 5, "com_cellphone_off", "intel" );
		break;
	case "wheresWei":
		// The Survival version of Wei includes the head in the same XModel.
		createTargets( state, level.survival_plus_wei, 1, "cha_acubasea_sc_sp", "wei" );
		break;
	case "supplyProtect":
		state.deadline = getTime() + 45000;
		state.abandon = getTime() + 10000;
		createTargets( state, level.survival_plus_uploads, 1, "com_plasticcase_enemy", "upload" );
		break;
	case "corruptedPower":
		foreach ( player in level.players )
			if ( player maps\mp\gametypes\_survival_laststand::standing() )
			{
				state.corrupted = player;
				player.survival_plus_corrupted_until = getTime() + 20000;
				break;
			}
		state.deadline = getTime() + 20000;
		break;
	default:
		startBonus( state, main );
		break;
	}
	foreach ( bonus in state.bonus )
		startBonus( state, bonus );
	level thread run( state );
}

broadcast( event, splash )
{
	foreach ( player in level.players )
		if ( isDefined( player.survival_cash ) )
		{
			if ( isDefined( splash ) )
				player maps\mp\gametypes\_survival_medals::queue( splash );
			player iPrintLn( level.survival_plus_event_names[event] );
		}
}

createTargets( state, positions, requested, model, purpose )
{
	state.required = min( requested, positions.size );
	createProps( state, positions, state.required, model, purpose );
}

createProps( state, positions, count, model, purpose )
{
	if ( positions.size == 0 )
		return;
	offset = randomInt( positions.size );
	stride = int( max( 1, positions.size / count ) );
	for ( i = 0; i < count; i++ )
	{
		origin = positions[( offset + i * stride ) % positions.size];
		floor = bulletTrace( origin + ( 0, 0, 32 ), origin - ( 0, 0, 96 ), false, undefined );
		if ( floor["fraction"] < 1 && purpose != "cutout" )
			origin = floor["position"];
		prop = spawn( "script_model", origin );
		prop setModel( model );
		prop.survival_plus_purpose = purpose;
		prop.survival_plus_hold_from = 0;
		prop.survival_plus_disabled_until = 0;
		state.nodes[state.nodes.size] = prop;
		if ( purpose == "safe" || purpose == "cutout" )
		{
			prop.health = 100000;
			prop setCanDamage( true );
			prop thread shootable( state );
		}
		else
		{
			prop notSolid();
			if ( purpose == "wei" )
				prop scriptModelPlayAnim( "surv_guest_wei_sleep_loop_01" );
			if ( purpose == "intel" )
			{
				prop.survival_plus_marker = waypoint( origin, "icon_objective_onscreen" );
				prop.survival_plus_marker.color = ( 0.45, 1, 0.45 );
				prop maps\mp\gametypes\_survival::addRadar( "icon_objective_onscreen", true );
			}
			else if ( purpose == "disable" || purpose == "generator" || purpose == "upload" )
				prop.survival_plus_marker = waypoint( origin, "compassping_enemy" );
		}
	}
}

waypoint( origin, icon )
{
	marker = newHudElem();
	marker.x = origin[0];
	marker.y = origin[1];
	marker.z = origin[2] + 38;
	marker setShader( icon, 16, 16 );
	marker setWaypoint( true, true, false );
	marker.hidewhendead = true;
	marker.archived = false;
	return marker;
}

advance( state, amount )
{
	if ( !isDefined( level.survival_plus_event ) || state != level.survival_plus_event || state.status != "active" )
		return;
	state.progress = min( state.required, state.progress + amount );
	if ( state.progress >= state.required )
		finish( state, true );
}

finish( state, success )
{
	if ( state.status != "active" )
		return;
	state.status = "failed";
	splash = "survival_trial_failed";
	if ( success )
	{
		state.status = "completed";
		splash = "survival_trial_completed";
		foreach ( player in level.players )
			if ( isDefined( player.survival_cash ) )
				player maps\mp\gametypes\_survival_match::recordChallengeProgress( "ch_survival_plus_trials", 1 );
		if ( isDefined( state.success ) && valid( state.success ) )
		{
			state.effect = state.success;
			startBonus( state, state.success );
		}
	}
	else if ( isDefined( state.failure ) )
	{
		state.effect = state.failure;
		if ( state.failure == "jamPlayers" )
			level.survival_plus_jam_through = state.wave + 1;
		else if ( state.failure == "cantGetAhead" )
			level.survival_plus_headshot_off = true;
		broadcast( state.failure );
	}
	if ( isDefined( state.corrupted ) )
	{
		state.corrupted.survival_plus_corrupted_until = undefined;
		state.corrupted iPrintLn( &"SURVIVAL_EVENTS_COOL_DOWN" );
	}
	foreach ( prop in state.nodes )
		if ( isDefined( prop ) )
			prop clearMarkers();
	broadcast( state.main, splash );
	codolPrintLn( "CoDOL survival Plus: wave " + state.wave + " task " + state.main + " " + state.status );
}

waveCleared()
{
	if ( isDefined( level.survival_plus_jam_through ) && level.survival_wave >= level.survival_plus_jam_through )
		level.survival_plus_jam_through = undefined;
	if ( isDefined( level.survival_plus_event ) && level.survival_plus_event.status == "active" )
		finish( level.survival_plus_event, false );
}

run( state )
{
	level endon( "survival_over" );
	while ( isDefined( level.survival_plus_event ) && state == level.survival_plus_event )
	{
		now = getTime();
		generatorsOff = 0;
		state.reset_deadline = undefined;
		foreach ( prop in state.nodes )
			if ( isDefined( prop ) )
				generatorsOff += prop updateProp( state, now );
		if ( state.status == "active" )
		{
			if ( state.main == "powerGrid" )
			{
				state.progress = generatorsOff;
				if ( generatorsOff == state.required )
					finish( state, true );
			}
			if ( state.main == "supplyProtect" )
			{
				if ( now >= state.abandon )
					finish( state, false );
				else if ( now >= state.deadline )
				{
					maps\mp\gametypes\_survival_plus_airdrop::taskSupplyDrop( state.nodes[0].origin, supplyReward() );
					finish( state, true );
				}
			}
			else if ( isDefined( state.deadline ) && now >= state.deadline )
				finish( state, state.main == "corruptedPower" );
		}
		wait 0.1;
	}
}

supplyReward()
{
	ticket = randomInt( 100 );
	if ( ticket < 30 )
		return "ammo";
	if ( ticket < 50 )
		return "sam_turret";
	if ( ticket < 70 )
		return "predator_missile";
	if ( ticket < 85 )
		return "mortar_mp";
	return "sentry";
}

updateProp( state, now )
{
	purpose = self.survival_plus_purpose;
	if ( purpose == "cutout" || purpose == "safe" )
		return 0;
	if ( purpose != "cash" && purpose != "coin" && state.status != "active" )
	{
		self removeProp();
		return 0;
	}
	range = 65;
	if ( purpose == "upload" )
		range = 260;
	if ( purpose == "generator" && now < self.survival_plus_disabled_until )
	{
		self clearPropUi();
		if ( !isDefined( state.reset_deadline ) || self.survival_plus_disabled_until < state.reset_deadline )
			state.reset_deadline = self.survival_plus_disabled_until;
		return 1;
	}
	user = maps\mp\gametypes\_survival::nearestPlayer( self.origin );
	touching = isDefined( user ) && distanceSquared( self.origin, user.origin ) <= range * range &&
		bulletTracePassed( user getEye(), self.origin + ( 0, 0, 10 ), false, self );
	if ( !touching )
	{
		self clearPropUi();
		return 0;
	}
	switch ( purpose )
	{
	case "upload":
		state.abandon = now + 6000;
		return 0;
	case "intel":
		user playLocalSound( "ui_mp_timer_countdown" );
		advance( state, 1 );
		self removeProp();
		return 0;
	case "coin":
		user maps\mp\gametypes\_survival_economy::bounty( "coin_dropper_pickup" );
		self removeProp();
		return 0;
	case "cash":
		user maps\mp\gametypes\_survival_economy::bounty( "cash_pickup_event" );
		self removeProp();
		return 0;
	case "wei":
		if ( user useButtonPressed() )
		{
			self clearPropUi();
			advance( state, 1 );
			self removeProp();
		}
		else
			self showPropHint( user, &"SURVIVAL_EVENTS_WAVE_WHERES_WEI_EVENT_USETEXT" );
		return 0;
	}
	if ( !user useButtonPressed() )
	{
		self clearPropProgress();
		self showPropHint( user, &"SURVIVAL_EVENTS_HOLD_TO_DISABLE_TARGET" );
		return 0;
	}
	if ( self.survival_plus_hold_from == 0 || !isDefined( self.survival_plus_user ) || self.survival_plus_user != user )
	{
		self clearPropUi();
		self.survival_plus_hold_from = now;
		self.survival_plus_user = user;
		user.survival_plus_event_use = self;
		self.survival_plus_progress = user maps\mp\gametypes\_survival_laststand::createReviveProgress(
			1200, false, &"SURVIVAL_EVENTS_DISABLING_TARGET" );
	}
	if ( now - self.survival_plus_hold_from < 1200 )
		return 0;
	self clearPropUi();
	if ( purpose == "disable" )
	{
		advance( state, 1 );
		self removeProp();
		return 0;
	}
	self.survival_plus_disabled_until = now + 12000;
	if ( !isDefined( state.reset_deadline ) || self.survival_plus_disabled_until < state.reset_deadline )
		state.reset_deadline = self.survival_plus_disabled_until;
	return 1;
}

showPropHint( user, hint )
{
	if ( isDefined( self.survival_plus_hint_user ) && self.survival_plus_hint_user != user )
		self clearPropHint();
	if ( !isDefined( self.survival_plus_hint_user ) )
	{
		self.survival_plus_hint_user = user;
		user.survival_plus_event_use = self;
		user forceUseHintOn( hint );
	}
}

clearPropHint()
{
	if ( isDefined( self.survival_plus_hint_user ) )
	{
		user = self.survival_plus_hint_user;
		self.survival_plus_hint_user = undefined;
		if ( isDefined( user.survival_plus_event_use ) && user.survival_plus_event_use == self )
		{
			user.survival_plus_event_use = undefined;
			user forceUseHintOff();
		}
	}
}

clearPropProgress()
{
	self.survival_plus_hold_from = 0;
	if ( isDefined( self.survival_plus_progress ) )
	{
		maps\mp\gametypes\_survival_laststand::destroyReviveProgress( self.survival_plus_progress );
		self.survival_plus_progress = undefined;
	}
	if ( isDefined( self.survival_plus_user ) )
	{
		user = self.survival_plus_user;
		self.survival_plus_user = undefined;
		if ( isDefined( user.survival_plus_event_use ) && user.survival_plus_event_use == self &&
			( !isDefined( self.survival_plus_hint_user ) || self.survival_plus_hint_user != user ) )
			user.survival_plus_event_use = undefined;
	}
}

clearPropUi()
{
	self clearPropProgress();
	self clearPropHint();
}

shootable( state )
{
	self endon( "death" );
	level endon( "survival_over" );
	total = 0;
	while ( isDefined( level.survival_plus_event ) && state == level.survival_plus_event )
	{
		self waittill( "damage", amount, attacker );
		if ( !isDefined( attacker ) || !isPlayer( attacker ) || !isDefined( attacker.survival_cash ) )
			continue;
		total += amount;
		if ( self.survival_plus_purpose == "safe" && total < 160 )
			continue;
		if ( self.survival_plus_purpose == "cutout" )
			attacker maps\mp\gametypes\_survival_economy::bounty( "popup_target_hit" );
		else
		{
			spot = [];
			spot[0] = self.origin;
			createProps( state, spot, 1, "ex_money_stack_01", "cash" );
		}
		self removeProp();
		return;
	}
}

clearMarkers()
{
	if ( isDefined( self.survival_plus_marker ) )
	{
		self.survival_plus_marker destroy();
		self.survival_plus_marker = undefined;
	}
	if ( isDefined( self.survival_radar_slot ) && isDefined( level.survival_radar[self.survival_radar_slot] ) )
		self maps\mp\gametypes\_survival::removeRadar();
}

removeProp()
{
	self clearPropUi();
	self clearMarkers();
	self delete();
}

startBonus( state, bonus )
{
	switch ( bonus )
	{
	case "radarReward":
		level.survival_plus_radar = true;
		break;
	case "blingForBrains":
		level.survival_plus_bling = true;
		break;
	case "cashPickup":
		createProps( state, level.survival_plus_points, min( 10, level.survival_plus_points.size ),
			"ex_money_stack_01", "cash" );
		break;
	case "safeCracker":
		createProps( state, level.survival_plus_wei, min( 3, level.survival_plus_wei.size ),
			"codo_static_peleliu_filecabinet_metal", "safe" );
		break;
	case "cutoutPopup":
		createProps( state, level.survival_plus_cutouts, min( 8, level.survival_plus_cutouts.size ),
			"com_plasticcase_enemy", "cutout" );
		break;
	case "coinChase":
		level thread coinRunner( state );
		break;
	case "skeetShoot":
		level thread skeet( state );
		break;
	}
	broadcast( bonus );
}

coinRunner( state )
{
	level endon( "survival_over" );
	if ( level.survival_groups.size == 0 )
		return;
	while ( isDefined( level.survival_plus_event ) && state == level.survival_plus_event &&
		codol_freeSurvivalActorSlots() <= 0 )
		wait 0.25;
	if ( !isDefined( level.survival_plus_event ) || state != level.survival_plus_event )
		return;
	group = level.survival_groups[randomInt( level.survival_groups.size )];
	actor = maps\mp\gametypes\_survival::spawnGround( "gs_coindropper", group.points[0] );
	if ( !isDefined( actor ) )
		return;
	state.runner = actor;
	actor.survival_wave = state.wave;
	actor.survival_plus_goal = actor;
	actor.ignoreall = true;
	actor codol_setDamageCallback( ::coinDamage );
	end = getTime() + 25000;
	while ( isDefined( actor ) && actor.health > 0 && isDefined( level.survival_plus_event ) &&
		state == level.survival_plus_event && getTime() < end )
	{
		group = level.survival_groups[randomInt( level.survival_groups.size )];
		actor setGoalPos( group.points[0].origin );
		wait 2.5;
	}
	if ( isDefined( actor ) )
		actor delete();
}

coinDamage( amount, attacker, direction, point, mod, model, tag, part, flags, weapon )
{
	// P2 weapon passives deferred post-0.10.0.
	if ( amount > 0 && isDefined( level.survival_plus_event ) && isDefined( attacker ) &&
		isPlayer( attacker ) && isDefined( attacker.survival_cash ) &&
		( !isDefined( self.survival_plus_coin_after ) || getTime() >= self.survival_plus_coin_after ) )
	{
		self.survival_plus_coin_after = getTime() + 100;
		spot = [];
		spot[0] = self.origin;
		createProps( level.survival_plus_event, spot, 1, "ex_money_stack_01", "coin" );
	}
}

skeet( state )
{
	level endon( "survival_over" );
	player = maps\mp\gametypes\_survival::nearestPlayer( ( 0, 0, 0 ) );
	if ( !isDefined( player ) )
		return;
	route = maps\mp\gametypes\_survival::airEntryRoute( player );
	if ( !isDefined( route ) )
		return;
	for ( i = 0; i < 2; i++ )
	{
		if ( !isDefined( level.survival_plus_event ) || state != level.survival_plus_event )
			return;
		entry = route.entry;
		heli = spawnVehicle( "vehicle_little_bird_armed", "survival_skeet", "littlebird_mp", entry.origin, entry.angles );
		if ( !isDefined( heli ) )
			return;
		heli setVehicleTeam( "axis" );
		heli.health = 400;
		heli.maxhealth = 400;
		heli vehicle_setSpeed( 80, 35 );
		heli setVehGoalPos( route.goal.origin, 1 );
		heli codol_setDamageCallback( ::skeetDamage );
		heli maps\mp\killstreaks\_helicopter::addToHeliList();
		heli thread skeetHit();
		state.skeet = heli;
		wait 8;
		if ( isDefined( heli ) )
			heli delete();
		wait 3;
	}
}

skeetDamage( amount, attacker, direction, point, mod, model, tag, part, flags, weapon )
{
	if ( amount > 0 && self.health <= 0 )
		self.survival_death_weapon = weapon;
}

skeetHit()
{
	self endon( "deleted" );
	self waittill( "death", attacker );
	if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.survival_cash ) )
		attacker maps\mp\gametypes\_survival_economy::creditKill( 250, undefined, self.survival_death_weapon );
	self delete();
}

recordKill( headshot )
{
	if ( !isDefined( level.survival_plus_event ) )
		return;
	state = level.survival_plus_event;
	if ( state.main == "headHunter" && headshot )
		advance( state, 1 );
	if ( state.main == "doubleKills" && self.survival_plus_combo >= 2 )
		advance( state, 1 );
}

clearState()
{
	if ( !isDefined( level.survival_plus_event ) )
		return;
	state = level.survival_plus_event;
	level.survival_plus_event = undefined;
	foreach ( prop in state.nodes )
		if ( isDefined( prop ) )
			prop removeProp();
	if ( isDefined( state.runner ) )
		state.runner delete();
	if ( isDefined( state.skeet ) )
		state.skeet delete();
}

cleanupOnEnd()
{
	level waittill( "survival_over" );
	clearState();
}

playerReady()
{
	self thread objectiveHud();
}

objectiveHud()
{
	self endon( "disconnect" );
	title = self line( 114, 1.1 );
	task = self line( 128, 1.35 );
	result = self line( 144, 1.1 );
	count = self line( 158, 1.1 );
	timer = self line( 172, 1.1 );
	timerLabel = self line( 172, 1.1 );
	timer.x = 176;
	effect = self line( 187, 1.1 );
	bar = self line( 157, 1.0 );
	bar setShader( "white", 112, 3 );
	bar.color = ( 0.12, 0.14, 0.16 );
	fill = self line( 157, 1.0 );
	fill.color = ( 0.2, 0.72, 0.51 );
	fill.sort = 2;
	title setText( &"SURVIVAL_EVENTS_OBJECTIVES_TITLE" );

	lastPrimary = "";
	lastEffect = "";
	lastStatus = "";
	lastDeadline = 0;
	lastRestart = false;
	lastRemaining = -1;
	lastWidth = -1;
	lastJammed = false;
	while ( !level.gameEnded )
	{
		now = getTime();
		taskJam = isDefined( level.survival_plus_jam_through );
		grenadeJam = isDefined( self.survival_plus_emp_until ) && now < self.survival_plus_emp_until;
		jammed = taskJam || grenadeJam;
		if ( jammed || lastJammed )
			self setEMPJammed( jammed );
		lastJammed = jammed;

		primary = "";
		status = "";
		reward = "";
		deadline = 0;
		restart = false;
		remaining = -1;
		width = -1;
		state = level.survival_plus_event;
		if ( isDefined( state ) )
		{
			primary = state.main;
			status = state.status;
			if ( isDefined( state.effect ) )
				reward = state.effect;
			else if ( state.bonus.size > 0 )
				reward = state.bonus[0];
			if ( state.status == "active" )
			{
				if ( isDefined( state.deadline ) )
					deadline = state.deadline;
				if ( isDefined( state.reset_deadline ) && state.reset_deadline < deadline )
				{
					deadline = state.reset_deadline;
					restart = true;
				}
				if ( primary == "launch" || primary == "powerGrid" )
					remaining = state.required - state.progress;
				else if ( primary == "headHunter" || primary == "doubleKills" || primary == "intelHunt" )
					width = int( 112 * state.progress / state.required );
			}
		}
		else if ( taskJam )
		{
			primary = "launch";
			status = "failed";
		}
		if ( taskJam )
			reward = "jamPlayers";
		else if ( isDefined( self.survival_plus_corrupted_until ) && now < self.survival_plus_corrupted_until )
			reward = "corruptedPower";

		if ( primary != lastPrimary && primary != "" )
		{
			if ( primary == "wheresWei" || primary == "supplyProtect" )
				task setText( level.survival_plus_descriptions[primary] );
			else
				task setText( level.survival_plus_event_names[primary] );
		}
		if ( status != lastStatus && status != "active" && status != "" )
		{
			if ( status == "failed" )
				result setText( &"SURVIVAL_EVENTS_OBJECTIVE_FAILED" );
			else
				result setText( &"SURVIVAL_EVENTS_OBJECTIVE_COMPLETED" );
		}
		if ( remaining != lastRemaining && remaining >= 0 )
			count setText( &"SURVIVAL_EVENTS_TARGETS_REMAINING", remaining );
		if ( deadline != lastDeadline && deadline > now )
		{
			timer setTimer( ( deadline - now ) / 1000.0 );
			if ( restart != lastRestart || lastDeadline == 0 )
			{
				if ( restart )
					timerLabel setText( &"SURVIVAL_EVENTS_WAVE_TIME_REMAINING_POWER" );
				else
					timerLabel setText( &"SURVIVAL_EVENTS_TIME_REMAINING" );
			}
		}
		if ( reward != lastEffect && reward != "" )
		{
			if ( reward == "corruptedPower" )
				effect setText( &"SURVIVAL_EVENTS_MULTIPLIER", 2 );
			else
				effect setText( level.survival_plus_event_names[reward] );
		}
		if ( width != lastWidth && width > 0 )
			fill setShader( "white", width, 3 );

		title.alpha = int( primary != "" || reward != "" );
		task.alpha = int( primary != "" );
		result.alpha = int( status != "" && status != "active" );
		count.alpha = int( remaining >= 0 );
		timer.alpha = int( deadline > now );
		timerLabel.alpha = timer.alpha;
		bar.alpha = int( width >= 0 );
		fill.alpha = int( width > 0 );
		effect.alpha = int( reward != "" );
		lastPrimary = primary;
		lastStatus = status;
		lastRemaining = remaining;
		lastDeadline = deadline;
		lastRestart = restart;
		lastWidth = width;
		lastEffect = reward;
		wait 0.1;
	}
	if ( lastJammed )
		self setEMPJammed( false );
	title destroy();
	task destroy();
	result destroy();
	count destroy();
	timer destroy();
	timerLabel destroy();
	effect destroy();
	bar destroy();
	fill destroy();
}

line( y, scale )
{
	elem = newClientHudElem( self );
	elem.horzAlign = "left";
	elem.vertAlign = "top";
	elem.alignX = "left";
	elem.alignY = "top";
	elem.x = 12;
	elem.y = y;
	elem.font = "default";
	elem.fontScale = scale;
	elem.archived = false;
	elem.hidewheninmenu = false;
	elem.hidewhendead = false;
	elem.alpha = 0;
	return elem;
}
