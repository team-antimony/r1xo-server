// SPDX-License-Identifier: AGPL-3.0-or-later
// Retail kiosk_zhunter_locker returns purchase_350+level / 381 / 384 / 383.
watch()
{
	self endon( "disconnect" );
	self thread responses();
	pressed = self useButtonPressed();
	lastHint = undefined;
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished )
	{
		down = self useButtonPressed();
		use = down && !pressed;
		pressed = down;
		hint = undefined;
		shop = undefined;
		if ( self.sessionstate == "playing" && !level.zhunt_cinematic )
			shop = self nearestShop();
		if ( !isDefined( shop ) && isDefined( self.zhunt.shop_open ) && self.zhunt.shop_open )
		{
			self.zhunt.shop_open = false;
			self.zhunt.bag_purchase = undefined;
			self maps\mp\gametypes\_zhunt_hud::closeShop();
		}
		if ( self.sessionstate == "playing" && !level.zhunt_cinematic && !self.zhunt.selecting_bag )
			hint = self handleUse( shop, use );
		if ( isDefined( hint ) && ( !isDefined( lastHint ) || hint != lastHint ) )
			self forceUseHintOn( hint );
		if ( !isDefined( hint ) && isDefined( lastHint ) )
			self forceUseHintOff();
		lastHint = hint;
		wait( 0.05 );
	}
	if ( isDefined( lastHint ) ) self forceUseHintOff();
}

handleUse( shop, use )
{
	if ( isDefined( level.zhunt_use_origin ) && distanceSquared( self.origin, level.zhunt_use_origin ) <= 120 * 120 )
	{
		if ( use ) level.zhunt_use_origin = undefined;
		return codol_localizedText( level.zhunt_use_hint );
	}
	service = self maps\mp\gametypes\_zhunt_vehicle_support::nearest();
	shopOpen = isDefined( self.zhunt.shop_open ) && self.zhunt.shop_open;
	if ( isDefined( shop ) && ( shopOpen || !isDefined( service ) ||
		distanceSquared( self.origin, shop.origin ) <= distanceSquared( self.origin, service.origin ) ) )
	{
		if ( use )
		{
			self.zhunt.shop_open = true;
			self maps\mp\gametypes\_zhunt_hud::openShop();
		}
		return codol_localizedText( "KIOSKS_USE_LOCKER" );
	}
	if ( !isDefined( service ) ) return undefined;
	if ( use ) self maps\mp\gametypes\_zhunt_vehicle_support::purchase( service );
	return maps\mp\gametypes\_zhunt_vehicle_support::hint( service );
}

nearestShop()
{
	best = undefined;
	distanceToBest = 120;
	foreach ( shop in getEntArray( "kiosk_zhunt", "targetname" ) )
	{
		d = distance( self.origin, shop.origin );
		if ( d < distanceToBest )
		{
			best = shop;
			distanceToBest = d;
		}
	}
	return best;
}

responses()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( menu != "kiosk_zhunter_locker" )
			continue;
		if ( response == "quit" || response == "back" || response == "cancel" )
		{
			self.zhunt.shop_open = false;
			continue;
		}
		parts = strTok( response, "_" );
		if ( parts.size != 2 || parts[0] != "purchase" )
			continue;
		self purchase( int( parts[1] ) );
	}
}

purchase( id, executor, quote )
{
	if ( !isDefined( executor ) ) executor = self;
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished || level.zhunt_cinematic ||
	     self.sessionstate != "playing" || self.zhunt.purchasing )
		return false;
	station = executor nearestShop();
	if ( !isDefined( station ) )
		return false;
	if ( id != 350 + self.zhunt.rank && id != 381 && id != 383 && id != 384 )
		return false;
	action = tableLookup( "mp/kiosks.csv", 0, id, 1 );
	category = tableLookup( "mp/kiosks.csv", 0, id, 2 );
	price = int( tableLookup( "mp/kiosks.csv", 0, id, 3 ) );
	if ( category != "zhunt" || price <= 0 || self.zhunt.cash < price )
		return false;
	if ( executor != self && ( !isDefined( quote ) || !isDefined( quote.shop ) || quote.shop != station ||
	     quote.price != price || quote.id != id ||
	     !( ( action == "zhunt_weapon_upgrade" && id == 350 + self.zhunt.rank && quote.code == 22 ) ||
	        ( action == "zhunt_weapon_duplicate" && quote.code == 21 && isDefined( quote.weapon ) &&
	          executor getCurrentWeapon() == quote.weapon && executor hasWeapon( quote.weapon ) &&
	          ( quote.weapon == executor.primaryWeapon || quote.weapon == executor.secondaryWeapon ) ) ) ||
	     !bulletTracePassed( executor getEye(), station.origin + ( 0, 0, 42 ), false, executor ) ) )
		return false;
	if ( action == "zhunt_give_locker" )
	{
		self.zhunt.bag_purchase = price;
		self.zhunt.selecting_bag = true;
		self maps\mp\gametypes\_zhunt_hud::closeShop();
		self thread maps\mp\gametypes\_zhunt_player::openBackpack();
		return true;
	}
	self.zhunt.purchasing = true;
	ok = false;
	switch ( action )
	{
	case "zhunt_weapon_upgrade":
		if ( tableLookup( "mp/zhunt_weapon_upgrade.csv", 0, self.zhunt.rank + 1, 0 ) != "" )
		{
			oldMax = self.maxhealth;
			self.zhunt.rank++;
			self maps\mp\gametypes\_zhunt_weapons::updatePistolClipScale();
			self.maxhealth = self maps\mp\gametypes\_zhunt_player::healthForRank();
			if ( self.sessionstate == "playing" && isAlive( self ) )
				self.health = int( min( self.maxhealth, self.health + self.maxhealth - oldMax ) );
			ok = true;
		}
		break;
	case "zhunt_weapon_duplicate":
		ok = executor duplicate();
		break;
	case "zhunt_give_consumable":
		ok = self maps\mp\gametypes\_zhunt_consumables::refillEquipment();
		if ( self maps\mp\gametypes\_zhunt_consumables::giveRandom() )
			ok = true;
		break;
	}
	if ( ok )
	{
		self.zhunt.cash -= price;
		self notify( "zhunt_purchase", id, price );
	}
	self.zhunt.purchasing = false;
	return ok;
}

finishBagPurchase( bag )
{
	price = self.zhunt.bag_purchase;
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished || self.sessionstate != "playing" || !isDefined( self nearestShop() ) || self.zhunt.cash < price )
	{
		self.zhunt.bag_purchase = undefined;
		self.zhunt.selecting_bag = false;
		self closepopupMenu();
		return false;
	}
	old = self.zhunt.bag;
	self.zhunt.bag = bag;
	if ( !self maps\mp\gametypes\_zhunt_player::giveBackpack() )
	{
		self.zhunt.bag = old;
		return false;
	}
	self.zhunt.cash -= price;
	self.zhunt.bag_purchase = undefined;
	self maps\mp\gametypes\_zhunt_weapons::inventoryChanged();
	return true;
}

duplicate()
{
	weapon = self getCurrentWeapon();
	if ( weapon == "none" || !self hasWeapon( weapon ) )
		return false;
	base = self maps\mp\gametypes\_zhunt_weapons::duplicableWeapon( weapon );
	if ( base != weapon )
	{
		self maps\mp\gametypes\_zhunt_weapons::playerStopped( "duplicate" );
		weapon = base;
	}
	clip = self getWeaponAmmoClip( weapon );
	clip_left = undefined;
	if ( codol_getWeaponBaseName( weapon ) == "deserteaglespecial_mp" || isSubStr( weapon, "akimbo" ) )
		clip_left = self getWeaponAmmoClip( weapon, "left" );
	stock = self getWeaponAmmoStock( weapon );
	dropped = self dropItem( weapon );
	if ( !isDefined( dropped ) )
		return false;
	// Retain this player's exact recipe/ammo; the native dropped weapon is a
	// real pickup for another player, with the engine's normal pickup rules.
	if ( !self hasWeapon( weapon ) )
		self giveWeapon( weapon );
	self setWeaponAmmoStock( weapon, stock );
	self setWeaponAmmoClip( weapon, clip );
	if ( isDefined( clip_left ) )
		self setWeaponAmmoClip( weapon, clip_left, "left" );
	self switchToWeapon( weapon );
	// A restored escort kit has no player backpack, UI or rank session.
	if ( !isDefined( self.pveOwner ) )
		self maps\mp\gametypes\_zhunt_weapons::inventoryChanged();
	return true;
}

escortOffers( menu )
{
	if ( self.zhunt.purchasing || self.zhunt.selecting_bag || self.laststand ||
	     ( isDefined( self.zhunt.shop_open ) && self.zhunt.shop_open ) )
		return;
	if ( isDefined( level.zhunt_use_origin ) && isDefined( level.zhunt_use_task ) )
	{
		point = level.zhunt_use_origin + ( 0, 0, 36 );
		if ( self common_scripts\_pve_companion::aimCost( menu, point, 90 ) >= 0 )
		{
			stand = self common_scripts\_pve_companion::approach( point, 62 );
			if ( isDefined( stand ) )
			{
				menu.interact = common_scripts\_pve_companion::offer( "启动当前防守任务", stand, 46 );
				menu.interact.task = level.zhunt_use_task;
			}
		}
	}
	self maps\mp\gametypes\_zhunt_vehicle_support::escortSupply( menu );
	id = 350 + self.zhunt.rank;
	price = int( tableLookup( "mp/kiosks.csv", 0, id, 3 ) );
	canUpgrade = price > 0 && tableLookup( "mp/kiosks.csv", 0, id, 1 ) == "zhunt_weapon_upgrade" &&
	             tableLookup( "mp/zhunt_weapon_upgrade.csv", 0, self.zhunt.rank + 1, 0 ) != "";
	weapon = menu.bot getCurrentWeapon();
	copyId = undefined;
	copyPrice = 0;
	if ( !isDefined( menu.interact ) && ( weapon == menu.bot.primaryWeapon || weapon == menu.bot.secondaryWeapon ) )
	{
		foreach ( row in strTok( "381 383 384", " " ) )
		{
			if ( tableLookup( "mp/kiosks.csv", 0, row, 1 ) != "zhunt_weapon_duplicate" ||
			     tableLookup( "mp/kiosks.csv", 0, row, 2 ) != "zhunt" )
				continue;
			copyPrice = int( tableLookup( "mp/kiosks.csv", 0, row, 3 ) );
			if ( copyPrice > 0 )
				copyId = int( row );
			break;
		}
	}
	foreach ( shop in getEntArray( "kiosk_zhunt", "targetname" ) )
	{
		target = shop.origin + ( 0, 0, 42 );
		cost = self common_scripts\_pve_companion::aimCost( menu, target, 72 );
		if ( cost < 0 )
			continue;
		stand = self common_scripts\_pve_companion::approach( target, 72 );
		if ( !isDefined( stand ) )
			continue;
		if ( isDefined( copyId ) && ( !isDefined( menu.interact ) || cost < menu.interact.aim ) )
		{
			copy = common_scripts\_pve_companion::offer( "复制随从当前枪械  现金 " + copyPrice, stand, 42 );
			copy.aim = cost;
			copy.shop = shop;
			copy.weapon = weapon;
			copy.id = copyId;
			copy.price = copyPrice;
			menu.interact = copy;
		}
		if ( !canUpgrade || ( isDefined( menu.buy ) && cost >= menu.buy.aim ) )
			continue;
		job = common_scripts\_pve_companion::offer( "提升装备等级  现金 " + price, stand, 42 );
		job.aim = cost;
		job.shop = shop;
		job.id = id;
		job.price = price;
		menu.buy = job;
	}
}

escortCommit( job, bot )
{
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished || level.zhunt_cinematic ||
	     self.zhunt.purchasing || self.zhunt.selecting_bag || self.laststand ||
	     ( isDefined( self.zhunt.shop_open ) && self.zhunt.shop_open ) )
		return false;
	if ( isDefined( job.weapon ) )
		return self purchase( job.id, bot, job );
	if ( job.code == 21 )
	{
		if ( !isDefined( level.zhunt_use_origin ) || !isDefined( level.zhunt_use_task ) ||
		     level.zhunt_use_task != job.task || distanceSquared( bot.origin, level.zhunt_use_origin ) > 120 * 120 ||
		     !bulletTracePassed( bot getEye(), level.zhunt_use_origin + ( 0, 0, 36 ), false, bot ) )
			return false;
		level.zhunt_use_origin = undefined;
		return true;
	}
	if ( isDefined( job.shop ) )
		return self purchase( job.id, bot, job );
	if ( !isDefined( job.service ) )
		return false;
	return self maps\mp\gametypes\_zhunt_vehicle_support::purchase( job.service, bot, job );
}
