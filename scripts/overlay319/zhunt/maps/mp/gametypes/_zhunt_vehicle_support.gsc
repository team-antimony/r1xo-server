// SPDX-License-Identifier: AGPL-3.0-or-later
// Chapter 1 footage at 15:50, 15:55, and 16:30 shows all three prices.
init()
{
	level.zhunt_supply = [];
	level.zhunt_supply_slots = [];
	level.zhunt_missile_ready = 0;
	foreach ( kind in strTok( "ammo|heal|missile", "|" ) )
	{
		slot = spawnStruct();
		slot.kind = kind;
		key = "ZHUNT_REFILL_AMMO_HINT";
		slot.price = 125;
		if ( kind == "heal" )
		{
			key = "ZHUNT_REGENERATE_HEALTH_HINT";
			slot.price = 75;
		}
		if ( kind == "missile" )
		{
			key = "ZHUNT_ACTIVATE_MISSILE_HINT";
			slot.price = 1000;
		}
		slot.hint = strRepl( codol_localizedText( key ), "&&1", "" + slot.price );
		level.zhunt_supply_slots[kind] = slot;
		if ( kind == "missile" ) continue;
		foreach ( box in getEntArray( "supply_" + kind, "targetname" ) )
		{
			station = spawnStruct();
			station.kind = kind;
			station.origin = box.origin;
			level.zhunt_supply[level.zhunt_supply.size] = station;
		}
	}
	precacheItem( "remote_vehicle_apc_guided_missile" );
	precacheModel( "tag_origin" );
	precacheString( &"ZHUNT_AMMO_REFILL" );
	precacheString( &"ZHUNT_HEALTH_HEALING" );
	level.zhunt_apc_heal_fx = loadFx( "zombie/champions/fx_zchamp_healing_zone" );
}

nearest()
{
	if ( !isDefined( level.zhunt_supply ) || self.sessionstate != "playing" || !isAlive( self ) )
		return undefined;
	best = undefined;
	limit = 110 * 110;
	foreach ( station in level.zhunt_supply )
	{
		d = distanceSquared( self.origin, station.origin );
		if ( d >= limit ) continue;
		limit = d;
		best = station;
	}
	truck = level.zhunt_vehicle;
	if ( !isDefined( truck ) || distanceSquared( self.origin, truck.origin ) > 360 * 360 )
		return best;
	// The two side panels move with the hull. The missile terminal is between
	// the two rear lamps; its screen is visible on the rear door at 16:30.
	level.zhunt_supply_slots["ammo"].origin = truck getTagOrigin( "tag_supply_left" );
	level.zhunt_supply_slots["heal"].origin = truck getTagOrigin( "tag_supply_right" );
	left = truck getTagOrigin( "tag_rear_light_left" );
	right = truck getTagOrigin( "tag_rear_light_right" );
	level.zhunt_supply_slots["missile"].origin = ( left + right ) * 0.5;
	foreach ( slot in level.zhunt_supply_slots )
	{
		d = distanceSquared( self.origin, slot.origin );
		if ( d >= limit ) continue;
		limit = d;
		best = slot;
	}
	return best;
}

hint( service )
{
	return level.zhunt_supply_slots[service.kind].hint;
}

purchase( service, executor, quote )
{
	if ( !isDefined( service ) || level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished || level.zhunt_cinematic ||
		!isDefined( self.zhunt ) || self.zhunt.purchasing || self.zhunt.selecting_bag || self.laststand ||
		( isDefined( self.zhunt.shop_open ) && self.zhunt.shop_open ) ||
		( isDefined( level.zhunt_use_origin ) && distanceSquared( self.origin, level.zhunt_use_origin ) <= 120 * 120 ) )
		return false;
	if ( !isDefined( executor ) ) executor = self;
	station = executor nearest();
	if ( !isDefined( station ) || station != service ) return false;
	vehicleSlot = level.zhunt_supply_slots[station.kind];
	price = vehicleSlot.price;
	if ( executor != self && ( !isDefined( quote ) || quote.price != price ||
	     ( station.kind != "ammo" && station.kind != "heal" ) ||
	     ( station == vehicleSlot && ( !isDefined( level.zhunt_vehicle ) || !isDefined( quote.truck ) ||
	       level.zhunt_vehicle != quote.truck ) ) ||
	     !bulletTracePassed( executor getEye(), station.origin + ( 0, 0, 16 ), false, executor ) ) )
		return false;
	if ( self.zhunt.cash < price )
	{
		self iPrintLn( &"ZHUNT_PURCHASE_INSUFFICIENT" );
		return false;
	}
	ok = false;
	switch ( station.kind )
	{
	case "heal":
		ok = self startHealing( station == vehicleSlot );
		break;
	case "ammo":
		ok = self refill();
		break;
	case "missile":
		if ( getTime() < level.zhunt_missile_ready )
		{
			self iPrintLn( &"ZHUNT_TURRET_MISSILE_COOLDOWN" );
			return false;
		}
		truck = level.zhunt_vehicle;
		ok = self fireMissile( truck, 0 );
		if ( ok )
		{
			level.zhunt_missile_ready = getTime() + 20000;
			self thread salvo( truck );
		}
		break;
	}
	// No transaction yields before this commit. One press can spend only
	// once, including two players using the same vehicle launcher.
	if ( ok )
	{
		self.zhunt.cash -= price;
		if ( station.kind == "ammo" && station == vehicleSlot )
			self showSupplyNotice( &"ZHUNT_AMMO_REFILL" );
	}
	return ok;
}

canUseHealing( origin )
{
	return self.sessionstate == "playing" && isAlive( self ) && !self.laststand &&
		self.health < self.maxhealth && distanceSquared( self.origin, origin ) < 160 * 160;
}

startHealing( vehicle )
{
	origin = self.origin;
	available = false;
	foreach ( player in level.players )
	{
		if ( !( player canUseHealing( origin ) ) ) continue;
		available = true;
		break;
	}
	if ( !available ) return false;

	if ( isDefined( self.zhunt_healing_anchor ) )
		clearHealing( self );
	anchor = spawn( "script_model", self.origin + (0,0,1) );
	anchor setModel( "tag_origin" );
	// The ring's normal is local +X. Keep it upright even when the owner
	// looks around, and follow the feet without inheriting player rotation.
	anchor.angles = vectorToAngles( (0,0,1) );
	self.zhunt_healing_anchor = anchor;
	anchor.notified = [];
	playFxOnTag( level.zhunt_apc_heal_fx, anchor, "tag_origin" );
	level thread maintainHealing( self, anchor, vehicle );
	return true;
}

healTeam( anchor, origin, vehicle )
{
	foreach ( player in level.players )
	{
		number = player getEntityNumber();
		if ( !( player canUseHealing( origin ) ) ) continue;
		if ( vehicle && isDefined( anchor.notified[number] ) ) continue;
		if ( vehicle )
			player.health = player.maxhealth;
		else
			player.health = int( min( player.maxhealth, player.health + ceil( player.maxhealth / 8.0 ) ) );
		if ( !isDefined( anchor.notified[number] ) )
		{
			player showSupplyNotice( &"ZHUNT_HEALTH_HEALING" );
			anchor.notified[number] = true;
		}
	}
}

maintainHealing( owner, anchor, vehicle )
{
	nextHeal = getTime();
	endTime = nextHeal + 4000;
	intervalMs = 500;
	if ( vehicle ) intervalMs = 100;
	while ( isDefined( anchor ) && isDefined( owner ) &&
		owner.sessionstate == "playing" && isAlive( owner ) && !owner.laststand &&
		getTime() < endTime && !level.zhunt_travelling &&
		!level.zhunt_cinematic && !level.zhunt_stage_finished && !level.gameEnded )
	{
		origin = owner.origin;
		anchor.origin = origin + (0,0,1);
		// Track motion every frame without increasing the healing rate.
		if ( getTime() >= nextHeal )
		{
			healTeam( anchor, origin, vehicle );
			nextHeal = getTime() + intervalMs;
		}
		wait( 0.05 );
	}
	if ( isDefined( anchor ) )
	{
		if ( isDefined( owner ) && isDefined( owner.zhunt_healing_anchor ) && owner.zhunt_healing_anchor == anchor )
			owner.zhunt_healing_anchor = undefined;
		stopFxOnTag( level.zhunt_apc_heal_fx, anchor, "tag_origin" );
		anchor delete();
	}
}

clearHealing( owner )
{
	if ( !isDefined( owner ) || !isDefined( owner.zhunt_healing_anchor ) ) return;
	anchor = owner.zhunt_healing_anchor;
	owner.zhunt_healing_anchor = undefined;
	if ( !isDefined( anchor ) ) return;
	stopFxOnTag( level.zhunt_apc_heal_fx, anchor, "tag_origin" );
	anchor delete();
}

clearAllHealing()
{
	foreach ( player in level.players )
		clearHealing( player );
}

showSupplyNotice( text )
{
	if ( isDefined( self.zhunt_vehicle_notice ) ) self.zhunt_vehicle_notice destroy();
	notice = newClientHudElem( self );
	notice.horzAlign = "center";
	notice.vertAlign = "middle";
	notice.alignX = "center";
	notice.alignY = "middle";
	notice.fontScale = 1.5;
	notice.y = -120;
	notice.foreground = true;
	notice.hidewheninmenu = true;
	notice.archived = false;
	notice.color = (0.24, 1, 0.24);
	notice setText( text );
	self.zhunt_vehicle_notice = notice;
	self thread clearSupplyNotice( notice );
}

clearSupplyNotice( notice )
{
	self endon( "disconnect" );
	wait( 1.75 );
	if ( isDefined( notice ) && notice == self.zhunt_vehicle_notice )
	{
		self.zhunt_vehicle_notice = undefined;
		notice destroy();
	}
}

refill()
{
	filled = false;
	foreach ( weapon in self getWeaponsListPrimaries() )
	{
		stock = self getWeaponAmmoStock( weapon );
		self giveMaxAmmo( weapon );
		if ( self getWeaponAmmoStock( weapon ) > stock ) filled = true;
	}
	// Enhanced Gaia temporarily removes the base recipe and restores this
	// saved reserve on expiry. Refill the carried gun across that transition.
	if ( isDefined( self.zhunt_weapon ) && self.zhunt_weapon.active == "core" && isDefined( self.zhunt_weapon.saved_weapon ) )
	{
		reserve = weaponMaxAmmo( self.zhunt_weapon.saved_weapon );
		if ( reserve > self.zhunt_weapon.saved_stock )
		{
			self.zhunt_weapon.saved_stock = reserve;
			filled = true;
		}
	}
	return filled;
}

fireMissile( truck, shot )
{
	start = missileOutlet( truck, shot );
	closest = 2200 * 2200;
	target = undefined;
	foreach ( enemy in level.zhunt_enemies )
	{
		if ( !isDefined( enemy ) || enemy.health <= 0 ) continue;
		point = enemy.origin + ( 0, 0, 32 );
		d = distanceSquared( start, point );
		if ( d >= closest ) continue;
		trace = bulletTrace( start, point, true, truck );
		if ( trace["fraction"] < 1 && ( !isDefined( trace["entity"] ) || trace["entity"] != enemy ) ) continue;
		closest = d;
		target = enemy;
	}
	if ( !isDefined( target ) ) return false;
	return launchMissile( self, start, target, (0,0,32) );
}

missileOutlet( truck, shot )
{
	side = "l";
	if ( shot % 2 ) side = "r";
	tag = "battery_" + side + "_vfx_0" + ( int( shot / 2 ) + 1 );
	return truck getTagOrigin( tag );
}

launchMissile( owner, start, target, offset )
{
	if ( isDefined( owner ) )
		rocket = magicBullet( "remote_vehicle_apc_guided_missile", start, target.origin + offset, owner );
	else
		rocket = magicBullet( "remote_vehicle_apc_guided_missile", start, target.origin + offset );
	if ( !isDefined( rocket ) ) return false;
	rocket missile_SetTargetEnt( target, offset );
	return true;
}

fireTitanSalvo( truck, boss )
{
	// One in-place reaction per salvo; the Titan's pain script reads this.
	if ( isDefined( boss ) )
		boss.zhunt_support_wave = getTime();
	for ( shot = 0; shot < 8; shot++ )
	{
		if ( !isDefined( truck ) || !isDefined( boss ) || boss.health <= 0 || level.zhunt_travelling )
			return;
		// Aim into the native actor bounds, below the model's raised torso.
		// The scripted support vehicle fires on behalf of the world.
		launchMissile( undefined, missileOutlet( truck, shot ), boss, (0,0,64) );
		wait( 1 );
	}
}

salvo( truck )
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	level endon( "zhunt_vehicle_shutdown" );
	for ( shot = 1; shot < 8; shot++ )
	{
		wait( 1 );
		if ( !isDefined( truck ) || !isDefined( level.zhunt_vehicle ) || truck != level.zhunt_vehicle || level.zhunt_travelling )
			return;
		self fireMissile( truck, shot );
	}
}

escortSupply( menu )
{
	if ( !isDefined( level.zhunt_supply ) )
		return;
	foreach ( station in level.zhunt_supply )
		self escortQuote( menu, station, station.origin, undefined );
	truck = level.zhunt_vehicle;
	if ( !isDefined( truck ) || distanceSquared( self.origin, truck.origin ) > 790 * 790 )
		return;
	self escortQuote( menu, level.zhunt_supply_slots["ammo"], truck getTagOrigin( "tag_supply_left" ), truck );
	self escortQuote( menu, level.zhunt_supply_slots["heal"], truck getTagOrigin( "tag_supply_right" ), truck );
}

escortQuote( menu, station, origin, truck )
{
	target = origin + ( 0, 0, 16 );
	cost = self common_scripts\_pve_companion::aimCost( menu, target, 58 );
	if ( cost < 0 || ( isDefined( menu.buy ) && cost >= menu.buy.aim ) )
		return;
	stand = self common_scripts\_pve_companion::approach( target, 60 );
	if ( !isDefined( stand ) )
		return;
	price = level.zhunt_supply_slots[station.kind].price;
	title = "补充弹药";
	if ( station.kind == "heal" )
		title = "购买治疗";
	job = common_scripts\_pve_companion::offer( title + "  现金 " + price, stand, 40 );
	job.aim = cost;
	job.service = station;
	job.truck = truck;
	job.price = price;
	menu.buy = job;
}
