// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( codol_isModelMounted( "com_plasticcase_friendly" ) )
		precacheModel( "com_plasticcase_friendly" );
	if ( codol_isModelMounted( "vehicle_ac130_low_mp" ) )
		precacheModel( "vehicle_ac130_low_mp" );
	precacheShader( "compass_objpoint_ammo_friendly" );
	precacheShader( "compass_objpoint_littlebird_friendly" );
	precacheShader( "compass_objpoint_c130_friendly" );
	precacheShader( keyShader( 1 ) );
	precacheShader( keyShader( 2 ) );
	precacheShader( "kiosk_item_armor_crate" );
	precacheShader( "kiosk_item_ammo" );
	precacheString( &"SURVIVAL_EVENTS_KEY_AIRDROP_INCOMING" );
	precacheString( &"SURVIVAL_EVENTS_KEY_AIRDROP_COUNTDOWN" );
	precacheString( &"SURVIVAL_EVENTS_KEY_AIRDROP_UNAVAILABLE" );
	precacheString( &"SURVIVAL_EVENTS_EXTRA_CASH_ROUND_PENDING" );
	precacheString( &"SURVIVAL_EVENTS_EXTRA_CASH_ROUND" );
	precacheString( &"SURVIVAL_CANNOT_CAPTURE_OWNED_ITEM" );
	precacheString( &"PLATFORM_GET_KILLSTREAK" );
	precacheString( &"MP_CAPTURING_CRATE" );
	level.survival_plus_box_bounds = codol_modelBounds( "com_plasticcase_friendly" );
	level.survival_plus_claim_prefix = codol_legacyHudText( "按住^2[{+activate}]^7获得^3" );
	level.survival_plus_claim_next = codol_legacyHudText( "双击查看下一个选项" );
	level.survival_plus_key_names = [];
	foreach ( index in strTok( "96 97 99 303 302", " " ) )
		level.survival_plus_key_names[int( index )] = codol_localizedText( tableLookup( "mp/kiosks.csv", 0, index, 4 ) );
	// This kiosks.csv entry has no mounted LocalizeEntry in the retail Survival zones.
	level.survival_plus_key_names[304] = codol_legacyHudText( "核打击" );
	level.survival_plus_drop_sites = [];
	if ( isDefined( level.struct ) )
		foreach ( node in level.struct )
			if ( isDefined( node.script_noteworthy ) && node.script_noteworthy == "survival_carepackage_loc" )
				level.survival_plus_drop_sites[level.survival_plus_drop_sites.size] = node.origin;
	if ( !level.survival_plus_drop_sites.size )
		foreach ( beacon in getEntArray( "airdropBeacon", "targetname" ) )
			level.survival_plus_drop_sites[level.survival_plus_drop_sites.size] = beacon.origin;
	level.survival_plus_drop_birds = getEntArray( "airdrop_littlebird", "targetname" );
	level thread markMatchEnd();
}

keyShader( key )
{
	if ( key == 2 )
		return "specialty_ck_goldkey";
	return "specialty_ck_silverkey";
}

canDeliver()
{
	return level.survival_plus_drop_sites.size > 0;
}

activate( key )
{
	if ( isDefined( level.survival_plus_key_period ) )
		return;
	period = 8;
	if ( key == 2 )
		period = 4;
	level.survival_plus_key_period = period;
	level.survival_plus_key_wave = int( level.survival_cleared ) + period;
	level.survival_plus_key_gold = key == 2;
	level.survival_plus_key_countdown = newHudElem();
	hud = level.survival_plus_key_countdown;
	hud.horzAlign = "left_adjustable";
	hud.vertAlign = "bottom_adjustable";
	hud.alignX = "left";
	hud.alignY = "bottom";
	hud.x = 6;
	hud.y = -92;
	hud.font = "big";
	hud.fontScale = 1.15;
	hud.color = ( 0.12, 0.57, 0.90 );
	hud.glowColor = ( 0.04, 0.16, 0.23 );
	hud.glowAlpha = 1;
	hud.hidewheninmenu = true;
	hud.hidewhendead = true;
	countdown( int( level.survival_cleared ) );
	level thread keyDrop();
	codolPrintLn( "CoDOL Survival Plus: key=" + key + " next drop on clear=" + level.survival_plus_key_wave );
}

keyDrop()
{
	if ( !canDeliver() || level.gameEnded )
		return;
	notifyTeam( &"SURVIVAL_EVENTS_KEY_AIRDROP_INCOMING" );
	level thread deliver( dropSite(), "key", 0, false );
}

countdown( cleared )
{
	if ( isDefined( level.survival_plus_key_countdown ) )
		level.survival_plus_key_countdown setText( &"SURVIVAL_EVENTS_KEY_AIRDROP_COUNTDOWN",
			max( 0, level.survival_plus_key_wave - cleared ) );
}

waveStarted( wave )
{
	if ( isDefined( level.survival_plus_extra_money_wave ) && level.survival_plus_extra_money_wave == wave )
		notifyTeam( &"SURVIVAL_EVENTS_EXTRA_CASH_ROUND" );
}

waveCleared( wave )
{
	if ( !isDefined( level.survival_plus_key_period ) )
		return;
	if ( level.survival_plus_key_wave <= wave )
	{
		level.survival_plus_key_wave = wave + level.survival_plus_key_period;
		level thread keyDrop();
	}
	countdown( wave );
}

orderExtraMoney()
{
	target = level.survival_wave + 1;
	if ( isDefined( level.survival_plus_extra_money_wave ) && level.survival_plus_extra_money_wave == target )
		return false;
	level.survival_plus_extra_money_wave = target;
	notifyTeam( &"SURVIVAL_EVENTS_EXTRA_CASH_ROUND_PENDING" );
	return true;
}

orderArmor()
{
	if ( !canDeliver() )
		return false;
	level thread deliver( dropSite( self.origin ), "armor", 0, false );
	return true;
}

taskSupplyDrop( origin, reward )
{
	index = strTok( "ammo predator_missile mortar_mp sam_turret sentry", " " );
	for ( i = 0; i < index.size; i++ )
		if ( index[i] == reward )
		{
			stock = 95 + i;
			if ( i == 0 )
				stock = 0;
			level thread deliver( origin, "task", stock, true );
			return;
		}
}

notifyTeam( caption )
{
	foreach ( player in level.players )
		if ( isDefined( player.survival_cash ) )
			player iPrintLnBold( caption );
}

dropSite( origin )
{
	sites = level.survival_plus_drop_sites;
	if ( !isDefined( origin ) )
		return sites[randomInt( sites.size )];
	best = undefined;
	bestDist = undefined;
	foreach ( site in sites )
	{
		dist = distanceSquared( site, origin );
		if ( !isDefined( bestDist ) || dist < bestDist )
		{
			best = site;
			bestDist = dist;
		}
	}
	return best;
}

deliver( origin, kind, reward, c130 )
{
	origin = landedOrigin( origin );
	drop = origin + ( 0, 0, 640 );
	direction = ( 1, 0, 0 );
	if ( level.survival_plus_drop_birds.size )
	{
		start = level.survival_plus_drop_birds[0].origin;
		delta = drop - start;
		horizontal = ( delta[0], delta[1], 0 );
		if ( lengthSquared( horizontal ) > 1 )
			direction = vectorNormalize( horizontal );
	}
	if ( c130 )
		drop += ( 0, 0, 360 );
	extent = common_scripts\utility::vector_multiply( direction, 2300 );
	model = "vehicle_little_bird_armed";
	radar = "compass_objpoint_littlebird_friendly";
	sound = "littlebird_engine_high";
	if ( c130 )
	{
		model = "vehicle_ac130_low_mp";
		radar = "compass_objpoint_c130_friendly";
		sound = "veh_ac130_dist_loop";
	}
	// Publish the aircraft on the same compass path as the other Survival markers.
	plane = spawn( "script_model", drop - extent );
	plane maps\mp\gametypes\_survival::addRadar( radar, true );
	if ( isDefined( plane.survival_radar_slot ) )
		objective_team( plane.survival_radar_slot, "allies" );
	plane setModel( model );
	plane.angles = vectorToAngles( direction );
	plane playLoopSound( sound );
	plane moveTo( drop + extent, 5 );
	level thread deletePlane( plane );
	wait( 2.5 );
	if ( level.gameEnded )
		return;
	box = spawn( "script_model", drop );
	if ( codol_isModelMounted( "com_plasticcase_friendly" ) )
		box setModel( "com_plasticcase_friendly" );
	box moveTo( origin, 2.05, 0.25, 0.10 );
	wait( 2.05 );
	if ( level.gameEnded )
	{
		box delete();
		return;
	}

	crate = spawnStruct();
	crate.box = box;
	crate.kind = kind;
	crate.origin = origin;
	crate.selection = 0;
	crate.revision = 0;
	crate.reward = reward;
	crate.usedBy = [];
	crate.marker = newHudElem();
	crate.marker.x = origin[0];
	crate.marker.y = origin[1];
	crate.marker.z = cratePoint( crate, true )[2];
	crate.marker.hidewheninmenu = true;
	if ( kind == "key" )
	{
		key = 1;
		if ( level.survival_plus_key_gold )
			key = 2;
		crate.marker setShader( keyShader( key ), 24, 24 );
	}
	else
		crate.marker setShader( "compass_objpoint_ammo_friendly", 16, 16 );
	crate.marker setWaypoint( true, true, false );
	crate.options = [];
	crate.options[0] = 96;
	crate.options[1] = 97;
	crate.options[2] = 99;
	crate.options[3] = 303;
	crate.options[4] = 302;
	if ( isDefined( level.survival_plus_key_gold ) && level.survival_plus_key_gold )
		crate.options[5] = 304;
	codolPrintLn( "CoDOL Survival Plus: landed " + kind + " reward=" + reward );
	boxWatch( crate );
}

landedOrigin( origin )
{
	bounds = level.survival_plus_box_bounds;
	floor = bulletTrace( origin + ( 0, 0, 48 ), origin - ( 0, 0, 160 ), false, undefined );
	if ( floor["fraction"] == 1 )
		return origin;
	ground = floor["position"][2];
	if ( !isDefined( bounds ) )
		return ( origin[0], origin[1], ground + 3 );

	// Keep the entire base above the road, including when a footprint crosses a slope.
	mins = bounds[0];
	maxs = bounds[1];
	x = [];
	x[0] = mins[0];
	x[1] = maxs[0];
	y = [];
	y[0] = mins[1];
	y[1] = maxs[1];
	foreach ( dx in x )
	{
		foreach ( dy in y )
		{
			corner = ( origin[0] + dx, origin[1] + dy, ground );
			support = bulletTrace( corner + ( 0, 0, 48 ), corner - ( 0, 0, 48 ), false, undefined );
			if ( support["fraction"] < 1 )
				ground = max( ground, support["position"][2] );
		}
	}
	return ( origin[0], origin[1], ground - mins[2] + 1 );
}

cratePoint( crate, marker )
{
	bounds = level.survival_plus_box_bounds;
	if ( !isDefined( bounds ) )
	{
		if ( marker )
			return crate.origin + ( 0, 0, 32 );
		return crate.origin + ( 0, 0, 18 );
	}
	if ( marker )
		return crate.origin + ( 0, 0, bounds[1][2] + 16 );
	return crate.origin + ( 0, 0, ( bounds[0][2] + bounds[1][2] ) * 0.5 );
}

deletePlane( plane )
{
	wait( 5 );
	if ( isDefined( plane ) )
	{
		plane maps\mp\gametypes\_survival::removeRadar();
		plane delete();
	}
}

boxWatch( crate )
{
	expiry = getTime() + 90000;
	while ( !level.gameEnded && !isDefined( crate.used ) && getTime() < expiry )
	{
		foreach ( player in level.players )
			if ( !isDefined( player.survival_plus_crate ) && player crateAvailable( crate ) )
			{
				player.survival_plus_crate = crate;
				player thread captureWatch( crate );
			}
		wait( 0.05 );
	}
	crate.used = true;
	crate.marker destroy();
	crate.box delete();
}

crateAvailable( crate )
{
	if ( self.isbot || !self maps\mp\gametypes\_survival_kiosk::available() ||
		isDefined( self.survival_kiosk_station ) || isDefined( self.survival_plus_event_use ) ||
		isDefined( crate.usedBy[self getEntityNumber()] ) )
		return false;
	if ( distanceSquared( self.origin, crate.origin ) > 92 * 92 )
		return false;
	point = cratePoint( crate, false );
	dir = vectorNormalize( point - self getEye() );
	if ( vectorDot( anglesToForward( self getPlayerAngles() ), dir ) < 0.50 )
		return false;
	trace = bulletTrace( self getEye(), point, false, self );
	return trace["fraction"] == 1 || trace["entity"] == crate.box;
}

captureWatch( crate )
{
	self endon( "disconnect" );
	hint = undefined;
	next = undefined;
	icon = undefined;
	if ( crate.kind == "key" )
	{
		hint = self crateHintLine( 83 );
		next = self crateHintLine( 94 );
		next setText( level.survival_plus_claim_next );
	}
	else
	{
		icon = self maps\mp\gametypes\_survival_laststand::reviveProgressElem( 0, 60 );
		icon.sort = 1;
		self forceUseHintOn( &"PLATFORM_GET_KILLSTREAK" );
	}
	seen = -1;
	hud = undefined;
	lastTap = -1000;
	downAt = undefined;
	pressed = self useButtonPressed();
	while ( !level.gameEnded && !isDefined( crate.used ) && self crateAvailable( crate ) )
	{
		now = getTime();
		if ( crate.revision != seen )
		{
			if ( isDefined( downAt ) )
			{
				downAt = undefined;
				self maps\mp\gametypes\_survival_laststand::destroyReviveProgress( hud );
				hud = undefined;
			}
			if ( crate.kind == "key" )
				hint setText( keyClaimText( crate ) );
			else
				icon setShader( crateIcon( crate ), 26, 26 );
			seen = crate.revision;
		}
		down = self useButtonPressed();
		if ( down && !pressed )
		{
			if ( crate.kind == "key" && now - lastTap <= 350 )
			{
				crate.selection = ( crate.selection + 1 ) % crate.options.size;
				crate.revision++;
				lastTap = -1000;
			}
			else
				downAt = now;
		}
		if ( down && isDefined( downAt ) && now - downAt >= 350 && !isDefined( hud ) )
		{
			if ( self alreadyOwns( crate ) )
			{
				self iPrintLn( &"SURVIVAL_CANNOT_CAPTURE_OWNED_ITEM" );
				downAt = undefined;
			}
			else
			{
				hud = self maps\mp\gametypes\_survival_laststand::createReviveProgress( 850, false );
				hud.label setText( &"MP_CAPTURING_CRATE" );
			}
		}
		if ( down && isDefined( downAt ) && now - downAt >= 1200 )
		{
			if ( self claim( crate ) )
				break;
			self maps\mp\gametypes\_survival_laststand::destroyReviveProgress( hud );
			hud = undefined;
			downAt = undefined;
		}
		if ( !down && pressed && isDefined( downAt ) )
		{
			if ( now - downAt < 350 )
				lastTap = now;
			self maps\mp\gametypes\_survival_laststand::destroyReviveProgress( hud );
			hud = undefined;
			downAt = undefined;
		}
		if ( crate.kind == "key" )
		{
			hint.alpha = !isDefined( hud );
			next.alpha = hint.alpha;
		}
		pressed = down;
		wait( 0.05 );
	}
	self maps\mp\gametypes\_survival_laststand::destroyReviveProgress( hud );
	if ( crate.kind == "key" )
	{
		hint destroy();
		next destroy();
	}
	else
	{
		self forceUseHintOff();
		icon destroy();
	}
	self.survival_plus_crate = undefined;
}

crateHintLine( y )
{
	elem = self maps\mp\gametypes\_survival_laststand::reviveProgressElem( 0, y );
	elem.archived = false;
	elem.hidewhendead = true;
	elem.font = "hudbig";
	elem.fontScale = 0.40;
	return elem;
}

keyClaimText( crate )
{
	return level.survival_plus_claim_prefix + level.survival_plus_key_names[crateReward( crate )] + "^7";
}

crateReward( crate )
{
	if ( crate.kind == "key" )
		return crate.options[crate.selection];
	return crate.reward;
}

crateIcon( crate )
{
	if ( crate.kind == "armor" )
		return "kiosk_item_armor_crate";
	if ( !crateReward( crate ) )
		return "kiosk_item_ammo";
	return maps\mp\gametypes\_survival_support::rewardIcon( crateReward( crate ) );
}

alreadyOwns( crate )
{
	index = crateReward( crate );
	return index && self maps\mp\gametypes\_survival_support::owns( index );
}

claim( crate )
{
	index = crateReward( crate );
	if ( crate.kind == "armor" )
	{
		if ( self.survival_armor >= 100 )
			return false;
		self.survival_armor = 100;
		crate.usedBy[self getEntityNumber()] = true;
	}
	else
	{
		if ( !index )
		{
			if ( !self maps\mp\gametypes\_survival_kiosk::refill() )
				return false;
		}
		else if ( !self maps\mp\gametypes\_survival_support::grant( index ) )
			return false;
		crate.used = true;
	}
	self playLocalSound( "ammo_crate_use" );
	codolPrintLn( "CoDOL Survival Plus: captured " + crate.kind + " reward=" + index );
	return true;
}

markMatchEnd()
{
	level waittill( "game_ended" );
	if ( isDefined( level.survival_plus_key_countdown ) )
		level.survival_plus_key_countdown destroy();
}
