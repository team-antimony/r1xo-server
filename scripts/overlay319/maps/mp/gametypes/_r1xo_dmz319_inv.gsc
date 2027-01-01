// SPDX-License-Identifier: AGPL-3.0-or-later
// Clean-room CoDOL 3.19 DMZ inventory, 2-slot weapon management, ground swap/drop,
// equipment, attachment composition, and B-screen dmz_loadout_drag menu handler.

#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;

dmzi_initPlayer()
{
	self.dmzArmor = 0;
	self.dmzLethal = "none";
	self.dmzTactical = "none";
	self.dmzPerkCount = 0;
	self.dmzAttachCount = 0;
	self.dmzEquippedAttach = 0;
	self.dmzHealthPacks = 0;
	self.dmzAttachBag = [];
	self.dmzAttachBag[0] = -1;
	self.dmzAttachBag[1] = -1;
	self.dmzAttachBag[2] = -1;
	self.dmzSlots = [];
	self.dmzSlots[0] = "";
	self.dmzSlots[1] = "";
	self.dmzSlotAtt = [];
	self.dmzSlotAtt[0] = "";
	self.dmzSlotAtt[1] = "";
	self.dmzPerksOwned = [];
	self codol_setarmor( 0 );
	self codol_dmzsetbagslot( 11, 0 );
	self codol_dmzsetbagslot( 12, 0 );
	self codol_dmzsetbagslot( 13, 0 );
	self codol_dmzsetbagslot( 14, 0 );
	self codol_dmzsetweaponattach( 0, "", "" );
	self codol_dmzsetweaponattach( 1, "", "" );
	self dmzi_clearPrompt();
}

dmzi_syncSlotsFromHeld()
{
	held = self getWeaponsListPrimaries();
	for ( s = 0; s < 2; s++ )
	{
		if ( self.dmzSlots[ s ] != "" && !self hasWeapon( self.dmzSlots[ s ] ) )
		{
			self.dmzSlots[ s ] = "";
			self.dmzSlotAtt[ s ] = "";
			self codol_dmzsetweaponattach( s, "", "" );
		}
	}
	for ( i = 0; i < held.size; i++ )
	{
		w = held[ i ];
		if ( self.dmzSlots[0] == w || self.dmzSlots[1] == w )
			continue;
		if ( self.dmzSlots[0] == "" )
			self.dmzSlots[0] = w;
		else if ( self.dmzSlots[1] == "" )
			self.dmzSlots[1] = w;
	}
}

dmzi_findWeaponSlot( weapon )
{
	self dmzi_syncSlotsFromHeld();
	if ( self.dmzSlots[0] == weapon )
		return 0;
	if ( self.dmzSlots[1] == weapon )
		return 1;
	return -1;
}

dmzi_activeWeaponSlot()
{
	self dmzi_syncSlotsFromHeld();
	cur = self getCurrentWeapon();
	if ( isDefined( cur ) && cur != "" && cur != "none" )
	{
		if ( self.dmzSlots[0] == cur )
			return 0;
		if ( self.dmzSlots[1] == cur )
			return 1;
	}
	if ( self.dmzSlots[1] != "" )
		return 1;
	return 0;
}

dmzi_weaponCount()
{
	self dmzi_syncSlotsFromHeld();
	n = 0;
	if ( self.dmzSlots[0] != "" )
		n++;
	if ( self.dmzSlots[1] != "" )
		n++;
	return n;
}

dmzi_attachIdxFromToken( tok )
{
	if ( !isDefined( tok ) || tok == "" )
		return -1;
	lo = toLower( tok );
	for ( i = 0; i < level.dmzAttachTokens.size; i++ )
	{
		if ( level.dmzAttachTokens[ i ] == lo )
			return i;
	}
	return -1;
}

dmzi_attachIdxFromLootRow( lootRow )
{
	name = tableLookupByRow( "mp/dmzLoot.csv", lootRow, 0 );
	if ( !isDefined( name ) || name == "" )
		return -1;
	return dmzi_attachIdxFromToken( name );
}

dmzi_weaponBaseFromLootRow( lootRow )
{
	w = tableLookupByRow( "mp/dmzLoot.csv", lootRow, 5 );
	if ( isDefined( w ) && w != "" )
		return w;
	raw = tableLookupByRow( "mp/dmzLoot.csv", lootRow, 0 );
	if ( !isDefined( raw ) || raw == "" )
		return "";
	parts = strTok( raw, "|" );
	if ( parts.size > 0 )
		return parts[ 0 ];
	return raw;
}

dmzi_applySlotAttach( slotIdx )
{
	w = self.dmzSlots[ slotIdx ];
	if ( w == "" )
	{
		self codol_dmzsetweaponattach( slotIdx, "", "" );
		return 0;
	}
	return self codol_dmzsetweaponattach( slotIdx, w, self.dmzSlotAtt[ slotIdx ] );
}

dmzi_recountEquippedAttach()
{
	total = 0;
	for ( s = 0; s < 2; s++ )
	{
		if ( self.dmzSlots[ s ] != "" && self.dmzSlotAtt[ s ] != "" )
			total += strTok( self.dmzSlotAtt[ s ], " " ).size;
	}
	self.dmzEquippedAttach = total;
}

dmzi_hasToken( listStr, tok )
{
	if ( !isDefined( listStr ) || listStr == "" )
		return false;
	arr = strTok( listStr, " " );
	for ( i = 0; i < arr.size; i++ )
	{
		if ( arr[ i ] == tok )
			return true;
	}
	return false;
}

dmzi_removeToken( listStr, tok )
{
	if ( !isDefined( listStr ) || listStr == "" )
		return "";
	arr = strTok( listStr, " " );
	out = "";
	for ( i = 0; i < arr.size; i++ )
	{
		if ( arr[ i ] == tok )
			continue;
		if ( out != "" )
			out += " ";
		out += arr[ i ];
	}
	return out;
}

dmzi_appendToken( listStr, tok )
{
	if ( !isDefined( listStr ) || listStr == "" )
		return tok;
	if ( dmzi_hasToken( listStr, tok ) )
		return listStr;
	return listStr + " " + tok;
}

dmzi_syncAttachBagSlot( bagIdx )
{
	idx = self.dmzAttachBag[ bagIdx ];
	if ( idx < 0 )
		self codol_dmzsetbagslot( 11 + bagIdx, 0 );
	else
		self codol_dmzsetbagslot( 11 + bagIdx, ( level.dmzAttachRows[ idx ] * 2 ) + 1 );
	cnt = 0;
	for ( i = 0; i < 3; i++ )
	{
		if ( self.dmzAttachBag[ i ] >= 0 )
			cnt++;
	}
	self.dmzAttachCount = cnt;
}

dmzi_emptyBagSlot()
{
	for ( s = 0; s < 3; s++ )
	{
		if ( self.dmzAttachBag[ s ] < 0 )
			return s;
	}
	return -1;
}

dmzi_ammoBucketForWeapon( weapon )
{
	cls = weaponClass( weapon );
	if ( cls == "pistol" || cls == "smg" )
		return "pstsmg";
	if ( cls == "spread" )
		return "shotgun";
	if ( cls == "rifle" || cls == "mg" )
		return "arlmg";
	if ( cls == "sniper" )
		return "sniper";
	return "arlmg";
}

dmzi_weaponCatForWeapon( weapon )
{
	cls = weaponClass( weapon );
	if ( cls == "pistol" )
		return "pistol";
	if ( cls == "smg" )
		return "smg";
	if ( cls == "spread" )
		return "shotgun";
	if ( cls == "mg" )
		return "lmg";
	if ( cls == "sniper" )
		return "sniper";
	if ( cls == "rocketlauncher" || cls == "grenade" )
		return "launcher";
	return "rifle";
}

dmzi_dropOrigin( player )
{
	ang = player getPlayerAngles();
	fwd = anglesToForward( ( 0, ang[1], 0 ) );
	raw = player.origin + fwd * 36 + ( 0, 0, 24 );
	tr = bullettrace( raw, raw + ( 0, 0, -256 ), false, player );
	if ( isDefined( tr ) && isDefined( tr["position"] ) )
		return tr["position"];
	return player.origin;
}

dmzi_spawnDroppedItem( origin, cat, player )
{
	item = spawn( "script_model", origin );
	if ( !isDefined( item ) )
		return undefined;
	model = dmzi_modelForCat( cat );
	if ( model != "" )
		item setModel( model );
	item.dmzCat = cat;
	item.dmzDropOwner = player;
	item.dmzDropUntil = getTime() + 1800;
	if ( !isDefined( level.dmzItems ) )
		level.dmzItems = [];
	level.dmzItems[ level.dmzItems.size ] = item;
	return item;
}

dmzi_modelForCat( cat )
{
	if ( cat == "armor" && level.dmzModelArmor != "" )
		return level.dmzModelArmor;
	if ( cat == "health" && level.dmzModelHealth != "" )
		return level.dmzModelHealth;
	if ( cat == "perk" && level.dmzModelPerk != "" )
		return level.dmzModelPerk;
	if ( cat == "attach" && level.dmzModelAttach != "" )
		return level.dmzModelAttach;
	if ( cat == "lethal" && level.dmzModelLethal != "" )
		return level.dmzModelLethal;
	if ( cat == "tactical" && level.dmzModelTactical != "" )
		return level.dmzModelTactical;
	if ( cat == "ammo" && level.dmzModelAmmo != "" )
		return level.dmzModelAmmo;
	return level.dmzModelWeapon;
}

dmzi_dropWeaponSlot( slotIdx, silent )
{
	self dmzi_syncSlotsFromHeld();
	w = self.dmzSlots[ slotIdx ];
	if ( w == "" )
		return false;
	att = self.dmzSlotAtt[ slotIdx ];
	clip = self getWeaponAmmoClip( w );
	stock = self getWeaponAmmoStock( w );
	self takeWeapon( w );
	self.dmzSlots[ slotIdx ] = "";
	self.dmzSlotAtt[ slotIdx ] = "";
	self codol_dmzsetweaponattach( slotIdx, "", "" );
	cat = dmzi_weaponCatForWeapon( w );
	item = dmzi_spawnDroppedItem( dmzi_dropOrigin( self ), cat, self );
	if ( isDefined( item ) )
	{
		item.dmzWeapon = w;
		item.dmzWeaponAtt = att;
		item.dmzClipAmmo = clip;
		item.dmzStockAmmo = stock;
	}
	other = 1 - slotIdx;
	if ( self.dmzSlots[ other ] != "" )
		self switchToWeapon( self.dmzSlots[ other ] );
	self dmzi_recountEquippedAttach();
	self dmzi_updateGearScore();
	if ( !silent && !self isBot() )
		self iPrintLn( "Dropped " + w );
	return true;
}

dmzi_equipWeaponInSlot( slotIdx, weapon, attStr, clipAmmo, stockAmmo )
{
	self.dmzSlots[ slotIdx ] = weapon;
	self.dmzSlotAtt[ slotIdx ] = "";
	if ( isDefined( attStr ) && attStr != "" )
		self.dmzSlotAtt[ slotIdx ] = attStr;
	self dmzi_applySlotAttach( slotIdx );
	self giveWeapon( weapon );
	if ( isDefined( clipAmmo ) && isDefined( stockAmmo ) )
	{
		self setWeaponAmmoClip( weapon, clipAmmo );
		self setWeaponAmmoStock( weapon, stockAmmo );
	}
	else
		self giveMaxAmmo( weapon );
	self switchToWeapon( weapon );
	self dmzi_recountEquippedAttach();
	self dmzi_updateGearScore();
}

dmzi_giveLootWeapon( player, item )
{
	w = item.dmzWeapon;
	att = undefined;
	if ( isDefined( item.dmzWeaponAtt ) )
		att = item.dmzWeaponAtt;
	clip = undefined;
	stock = undefined;
	if ( isDefined( item.dmzClipAmmo ) && isDefined( item.dmzStockAmmo ) )
	{
		clip = item.dmzClipAmmo;
		stock = item.dmzStockAmmo;
	}
	existing = player dmzi_findWeaponSlot( w );
	if ( existing >= 0 )
	{
		player giveMaxAmmo( w );
		return "Refilled ammo for " + w;
	}
	slotIdx = -1;
	if ( player.dmzSlots[0] == "" )
		slotIdx = 0;
	else if ( player.dmzSlots[1] == "" )
		slotIdx = 1;
	else
	{
		slotIdx = player dmzi_activeWeaponSlot();
		player dmzi_dropWeaponSlot( slotIdx, true );
	}
	player dmzi_equipWeaponInSlot( slotIdx, w, att, clip, stock );
	return "Picked up " + w;
}

dmzi_applyOffhand( player )
{
	lethal = "none";
	tactical = "none";
	if ( isDefined( player.dmzLethal ) && player.dmzLethal != "" )
		lethal = player.dmzLethal;
	if ( isDefined( player.dmzTactical ) && player.dmzTactical != "" )
		tactical = player.dmzTactical;
	player setOffhandEquipment( lethal, "none", tactical );
}

dmzi_dropOffhand( cat, silent )
{
	w = self.dmzLethal;
	if ( cat == "tactical" )
		w = self.dmzTactical;
	if ( !isDefined( w ) || w == "" || w == "none" )
		return false;
	if ( self hasWeapon( w ) )
		self takeWeapon( w );
	if ( cat == "lethal" )
		self.dmzLethal = "none";
	else
		self.dmzTactical = "none";
	dmzi_applyOffhand( self );
	item = dmzi_spawnDroppedItem( dmzi_dropOrigin( self ), cat, self );
	if ( isDefined( item ) )
		item.dmzOffhand = w;
	self dmzi_updateGearScore();
	if ( !silent && !self isBot() )
		self iPrintLn( "Dropped " + w );
	return true;
}

dmzi_takeOffhand( player, cat, weapon )
{
	if ( !isDefined( weapon ) || weapon == "" )
		return "";
	cur = player.dmzLethal;
	if ( cat == "tactical" )
		cur = player.dmzTactical;
	if ( isDefined( cur ) && cur != "" && cur != "none" && cur != weapon )
		player dmzi_dropOffhand( cat, true );
	player giveWeapon( weapon );
	player setWeaponAmmoClip( weapon, 2 );
	if ( cat == "lethal" )
		player.dmzLethal = weapon;
	else
		player.dmzTactical = weapon;
	dmzi_applyOffhand( player );
	player dmzi_updateGearScore();
	return "Picked up " + weapon;
}

dmzi_takePerk( player, perk )
{
	if ( !isDefined( perk ) || perk == "" )
		return "";
	if ( player hasPerk( perk ) )
		return "";
	player setPerk( perk );
	player.dmzPerksOwned[ player.dmzPerksOwned.size ] = perk;
	player.dmzPerkCount = player.dmzPerksOwned.size;
	player dmzi_updateGearScore();
	return "Picked up Perk: " + perk;
}

dmzi_takeAttach( player, idx )
{
	if ( !isDefined( idx ) || idx < 0 || idx >= level.dmzAttachRows.size )
		return "";
	slotIdx = player dmzi_emptyBagSlot();
	if ( slotIdx < 0 )
	{
		oldIdx = player.dmzAttachBag[ 0 ];
		item = dmzi_spawnDroppedItem( dmzi_dropOrigin( player ), "attach", player );
		if ( isDefined( item ) )
			item.dmzAttachIdx = oldIdx;
		slotIdx = 0;
	}
	player.dmzAttachBag[ slotIdx ] = idx;
	player dmzi_syncAttachBagSlot( slotIdx );
	player dmzi_updateGearScore();
	keyNum = 5 + slotIdx;
	return "Picked up " + level.dmzAttachNames[ idx ] + " (Key " + keyNum + " / B menu)";
}

dmzi_takeHealth( player, heal )
{
	if ( !isDefined( heal ) )
		heal = 50;
	if ( player.dmzHealthPacks < 5 )
	{
		player.dmzHealthPacks++;
		player codol_dmzsetbagslot( 14, player.dmzHealthPacks );
		if ( !player isBot() )
			player codol_dmzrefreshloadouts();
		return "Picked up Medkit (Press 4 to heal, " + player.dmzHealthPacks + "/5)";
	}
	if ( player.health < player.maxhealth )
	{
		player.health = int( min( player.maxhealth, player.health + heal ) );
		if ( !player isBot() )
			player codol_dmzrefreshloadouts();
		return "Medkit bag full - healed +" + heal + " HP";
	}
	if ( !player isBot() )
		player iPrintLnBold( &"DMZ_HEALTH_LOOT_FULL" );
	return "";
}

dmzi_takeArmor( player, tier )
{
	if ( !isDefined( tier ) )
		tier = 100;
	if ( player.dmzArmor >= 200 )
		return "";
	next = player.dmzArmor + tier;
	if ( next > 200 )
		next = 200;
	player.dmzArmor = next;
	player codol_setarmor( next );
	player dmzi_updateGearScore();
	return "Picked up Body Armor (" + next + "/200)";
}

dmzi_takeAmmo( player, bucket )
{
	player dmzi_syncSlotsFromHeld();
	refilled = 0;
	for ( s = 0; s < 2; s++ )
	{
		w = player.dmzSlots[ s ];
		if ( w == "" )
			continue;
		if ( isDefined( bucket ) && bucket != "" && dmzi_ammoBucketForWeapon( w ) != bucket )
			continue;
		player giveMaxAmmo( w );
		refilled++;
	}
	if ( refilled == 0 )
	{
		foreach ( held in player getWeaponsListPrimaries() )
			player giveMaxAmmo( held );
	}
	return "Picked up Ammo Pack";
}

dmzi_weaponNeedsAmmo( player, bucket )
{
	player dmzi_syncSlotsFromHeld();
	for ( s = 0; s < 2; s++ )
	{
		w = player.dmzSlots[ s ];
		if ( w == "" )
			continue;
		if ( isDefined( bucket ) && bucket != "" && dmzi_ammoBucketForWeapon( w ) != bucket )
			continue;
		if ( player getWeaponAmmoStock( w ) < weaponMaxAmmo( w ) )
			return true;
	}
	return false;
}

dmzi_itemActionOffhand( player, item, cat )
{
	cur = player.dmzLethal;
	if ( cat == "tactical" )
		cur = player.dmzTactical;
	if ( !isDefined( cur ) || cur == "" || cur == "none" )
		return "auto";
	if ( cur == item.dmzOffhand )
	{
		if ( player getWeaponAmmoClip( cur ) < 2 )
			return "auto";
		return "none";
	}
	return "swap";
}

dmzi_itemAction( player, item )
{
	cat = item.dmzCat;
	if ( cat == "health" )
	{
		if ( player.dmzHealthPacks < 5 || player.health < player.maxhealth )
			return "auto";
		return "none";
	}
	if ( cat == "armor" )
	{
		if ( player.dmzArmor < 200 )
			return "auto";
		return "none";
	}
	if ( cat == "ammo" )
	{
		b = undefined;
		if ( isDefined( item.dmzAmmoBucket ) )
			b = item.dmzAmmoBucket;
		if ( dmzi_weaponNeedsAmmo( player, b ) )
			return "auto";
		return "none";
	}
	if ( cat == "perk" )
	{
		if ( isDefined( item.dmzPerk ) && !player hasPerk( item.dmzPerk ) )
			return "auto";
		return "none";
	}
	if ( cat == "attach" )
	{
		if ( player dmzi_emptyBagSlot() >= 0 )
			return "auto";
		return "swap";
	}
	if ( cat == "lethal" || cat == "tactical" )
		return dmzi_itemActionOffhand( player, item, cat );
	if ( isDefined( item.dmzWeapon ) )
	{
		if ( player dmzi_findWeaponSlot( item.dmzWeapon ) >= 0 )
		{
			if ( player getWeaponAmmoStock( item.dmzWeapon ) < weaponMaxAmmo( item.dmzWeapon ) )
				return "auto";
			return "none";
		}
		if ( player dmzi_weaponCount() < 2 )
			return "auto";
		return "swap";
	}
	return "none";
}

dmzi_itemLabel( item )
{
	cat = item.dmzCat;
	if ( cat == "attach" && isDefined( item.dmzAttachIdx ) )
		return level.dmzAttachNames[ item.dmzAttachIdx ];
	if ( ( cat == "lethal" || cat == "tactical" ) && isDefined( item.dmzOffhand ) )
		return item.dmzOffhand;
	if ( isDefined( item.dmzWeapon ) )
		return item.dmzWeapon;
	return cat;
}

dmzi_pickupSoundForCat( cat )
{
	if ( cat == "armor" )
		return "armor_pickup";
	if ( cat == "health" )
		return "health_pickup";
	if ( cat == "perk" )
		return "perk_pickup";
	if ( cat == "attach" )
		return "attachment_pickup";
	if ( cat == "ammo" )
		return "ammo_pickup";
	return "scavenger_pack_pickup";
}

dmzi_pickupItem( player, item )
{
	if ( !isDefined( item ) || !isDefined( player ) || !isAlive( player ) )
		return;
	cat = item.dmzCat;
	msg = "";
	if ( cat == "health" )
		msg = dmzi_takeHealth( player, item.dmzHeal );
	else if ( cat == "armor" )
		msg = dmzi_takeArmor( player, item.dmzArmorTier );
	else if ( cat == "ammo" )
		msg = dmzi_takeAmmo( player, item.dmzAmmoBucket );
	else if ( cat == "lethal" || cat == "tactical" )
		msg = dmzi_takeOffhand( player, cat, item.dmzOffhand );
	else if ( cat == "perk" )
		msg = dmzi_takePerk( player, item.dmzPerk );
	else if ( cat == "attach" )
		msg = dmzi_takeAttach( player, item.dmzAttachIdx );
	else
		msg = dmzi_giveLootWeapon( player, item );
	if ( msg == "" )
		return;
	level.dmzLootCollected++;
	codol_dmzsetmatchstat( 3, level.dmzLootCollected );
	if ( !player isBot() )
	{
		player playLocalSound( dmzi_pickupSoundForCat( cat ) );
		player codol_dmzrefreshloadouts();
		player iPrintLn( msg );
	}
	item delete();
}

dmzi_setPrompt( text )
{
	if ( self isBot() )
		return;
	if ( !isDefined( self.dmzPromptHud ) )
	{
		hud = newClientHudElem( self );
		hud.alignX = "center";
		hud.alignY = "bottom";
		hud.horzAlign = "center";
		hud.vertAlign = "bottom";
		hud.x = 0;
		hud.y = -112;
		hud.fontScale = 1.4;
		hud.color = ( 1, 0.92, 0.65 );
		hud.alpha = 0;
		self.dmzPromptHud = hud;
	}
	if ( !isDefined( self.dmzPromptText ) || self.dmzPromptText != text )
	{
		self.dmzPromptText = text;
		self.dmzPromptHud setText( text );
	}
	self.dmzPromptHud.alpha = 1;
}

dmzi_clearPrompt()
{
	if ( isDefined( self.dmzPromptHud ) )
	{
		self.dmzPromptHud destroy();
		self.dmzPromptHud = undefined;
	}
	self.dmzPromptText = undefined;
}

dmzi_nearestLootItem()
{
	if ( !isDefined( level.dmzItems ) || level.dmzItems.size == 0 )
		return undefined;
	now = getTime();
	best = undefined;
	bestDistSq = 4624;
	for ( i = 0; i < level.dmzItems.size; i++ )
	{
		item = level.dmzItems[ i ];
		if ( !isDefined( item ) )
			continue;
		if ( isDefined( item.dmzDropOwner ) && item.dmzDropOwner == self && isDefined( item.dmzDropUntil ) && now < item.dmzDropUntil )
			continue;
		d = distanceSquared( self.origin, item.origin );
		if ( d < bestDistSq )
		{
			act = dmzi_itemAction( self, item );
			if ( act == "none" )
				continue;
			bestDistSq = d;
			best = item;
		}
	}
	return best;
}

dmzi_watchGroundLoot()
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "game_ended" );
	useHeld = false;
	for ( ;; )
	{
		wait 0.1;
		if ( !isAlive( self ) || self.sessionstate != "playing" )
		{
			self dmzi_clearPrompt();
			continue;
		}
		item = self dmzi_nearestLootItem();
		if ( !isDefined( item ) )
		{
			self dmzi_clearPrompt();
			useHeld = self useButtonPressed();
			continue;
		}
		act = dmzi_itemAction( self, item );
		if ( act == "auto" )
		{
			self dmzi_clearPrompt();
			dmzi_pickupItem( self, item );
			continue;
		}
		if ( self isBot() )
			continue;
		self dmzi_setPrompt( "Press [F] to swap for " + dmzi_itemLabel( item ) );
		pressed = self useButtonPressed();
		if ( pressed && !useHeld )
		{
			self dmzi_clearPrompt();
			dmzi_pickupItem( self, item );
		}
		useHeld = pressed;
	}
}

dmzi_useMedkit()
{
	if ( self.dmzHealthPacks <= 0 )
	{
		self iPrintLn( "No medkits in inventory." );
		return;
	}
	if ( self.health >= self.maxhealth )
	{
		self iPrintLnBold( &"DMZ_HEALTH_LOOT_FULL" );
		return;
	}
	self.dmzHealthPacks--;
	self codol_dmzsetbagslot( 14, self.dmzHealthPacks );
	self.health = int( min( self.maxhealth, self.health + 50 ) );
	self playLocalSound( "heal_inject" );
	if ( !self isBot() )
		self codol_dmzrefreshloadouts();
	self iPrintLn( "Used Medkit (+50 HP, " + self.dmzHealthPacks + " left)" );
}

dmzi_mountAttachOnSlot( slotIdx, attIdx )
{
	self dmzi_syncSlotsFromHeld();
	w = self.dmzSlots[ slotIdx ];
	if ( w == "" || attIdx < 0 || attIdx >= level.dmzAttachTokens.size )
		return false;
	tok = level.dmzAttachTokens[ attIdx ];
	if ( dmzi_hasToken( self.dmzSlotAtt[ slotIdx ], tok ) )
	{
		self iPrintLn( level.dmzAttachNames[ attIdx ] + " already mounted on " + w );
		return false;
	}
	oldAtt = self.dmzSlotAtt[ slotIdx ];
	nextAtt = dmzi_appendToken( oldAtt, tok );
	self.dmzSlotAtt[ slotIdx ] = nextAtt;
	mounted = self dmzi_applySlotAttach( slotIdx );
	if ( mounted <= strTok( oldAtt, " " ).size )
	{
		self.dmzSlotAtt[ slotIdx ] = oldAtt;
		self dmzi_applySlotAttach( slotIdx );
		self iPrintLn( level.dmzAttachNames[ attIdx ] + " is not compatible with " + w );
		return false;
	}
	if ( tok == "fastmags" )
		self setPerk( "specialty_fastreload" );
	self dmzi_recountEquippedAttach();
	self dmzi_updateGearScore();
	return true;
}

dmzi_useAttachSlot( bagIdx )
{
	if ( bagIdx < 0 || bagIdx > 2 )
		return;
	attIdx = self.dmzAttachBag[ bagIdx ];
	if ( attIdx < 0 )
		return;
	slotIdx = self dmzi_activeWeaponSlot();
	if ( self.dmzSlots[ slotIdx ] == "" )
	{
		self iPrintLn( "Hold a weapon to equip " + level.dmzAttachNames[ attIdx ] );
		return;
	}
	if ( !self dmzi_mountAttachOnSlot( slotIdx, attIdx ) )
		return;
	self.dmzAttachBag[ bagIdx ] = -1;
	self dmzi_syncAttachBagSlot( bagIdx );
	self playLocalSound( "scavenger_pack_pickup" );
	self iPrintLn( "Mounted " + level.dmzAttachNames[ attIdx ] + " on " + self.dmzSlots[ slotIdx ] );
}

dmzi_watchUseKey( eventName, slotKind, slotIdx )
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( eventName );
		if ( !isAlive( self ) || self.sessionstate != "playing" )
			continue;
		if ( slotKind == "medkit" )
			self dmzi_useMedkit();
		else
			self dmzi_useAttachSlot( slotIdx );
	}
}

dmzi_bindHotkeys()
{
	if ( self isBot() )
		return;
	self notifyOnPlayerCommand( "dmz_use_medkit", "+actionslot 2" );
	self notifyOnPlayerCommand( "dmz_use_att0", "+actionslot 3" );
	self notifyOnPlayerCommand( "dmz_use_att1", "+actionslot 4" );
	self notifyOnPlayerCommand( "dmz_use_att2", "+actionslot 1" );
	self notifyOnPlayerCommand( "dmz_use_att2_alt", "+actionslot 5" );
	self thread dmzi_watchUseKey( "dmz_use_medkit", "medkit", 0 );
	self thread dmzi_watchUseKey( "dmz_use_att0", "attach", 0 );
	self thread dmzi_watchUseKey( "dmz_use_att1", "attach", 1 );
	self thread dmzi_watchUseKey( "dmz_use_att2", "attach", 2 );
	self thread dmzi_watchUseKey( "dmz_use_att2_alt", "attach", 2 );
}

dmzi_menuEquipAttach( wepRow, attRow )
{
	w = dmzi_weaponBaseFromLootRow( wepRow );
	attIdx = dmzi_attachIdxFromLootRow( attRow );
	slotIdx = self dmzi_findWeaponSlot( w );
	if ( slotIdx < 0 || attIdx < 0 )
		return;
	bagIdx = -1;
	for ( b = 0; b < 3; b++ )
	{
		if ( self.dmzAttachBag[ b ] == attIdx )
		{
			bagIdx = b;
			break;
		}
	}
	if ( bagIdx < 0 )
		return;
	if ( !self dmzi_mountAttachOnSlot( slotIdx, attIdx ) )
		return;
	self.dmzAttachBag[ bagIdx ] = -1;
	self dmzi_syncAttachBagSlot( bagIdx );
	self playLocalSound( "scavenger_pack_pickup" );
	self iPrintLn( "Mounted " + level.dmzAttachNames[ attIdx ] + " on " + w );
}

dmzi_menuDetachAttach( wepRow, attRow )
{
	w = dmzi_weaponBaseFromLootRow( wepRow );
	attIdx = dmzi_attachIdxFromLootRow( attRow );
	slotIdx = self dmzi_findWeaponSlot( w );
	if ( slotIdx < 0 || attIdx < 0 )
		return;
	tok = level.dmzAttachTokens[ attIdx ];
	if ( !dmzi_hasToken( self.dmzSlotAtt[ slotIdx ], tok ) )
		return;
	bagIdx = self dmzi_emptyBagSlot();
	if ( bagIdx < 0 )
	{
		self iPrintLn( "Attachment bag is full." );
		return;
	}
	self.dmzSlotAtt[ slotIdx ] = dmzi_removeToken( self.dmzSlotAtt[ slotIdx ], tok );
	self dmzi_applySlotAttach( slotIdx );
	self.dmzAttachBag[ bagIdx ] = attIdx;
	self dmzi_syncAttachBagSlot( bagIdx );
	self dmzi_recountEquippedAttach();
	self dmzi_updateGearScore();
	self iPrintLn( "Detached " + level.dmzAttachNames[ attIdx ] + " to bag" );
}

dmzi_menuMoveAttach( srcRow, dstRow, attRow )
{
	srcW = dmzi_weaponBaseFromLootRow( srcRow );
	dstW = dmzi_weaponBaseFromLootRow( dstRow );
	attIdx = dmzi_attachIdxFromLootRow( attRow );
	srcSlot = self dmzi_findWeaponSlot( srcW );
	dstSlot = self dmzi_findWeaponSlot( dstW );
	if ( srcSlot < 0 || dstSlot < 0 || srcSlot == dstSlot || attIdx < 0 )
		return;
	tok = level.dmzAttachTokens[ attIdx ];
	if ( !dmzi_hasToken( self.dmzSlotAtt[ srcSlot ], tok ) )
		return;
	if ( !self dmzi_mountAttachOnSlot( dstSlot, attIdx ) )
		return;
	self.dmzSlotAtt[ srcSlot ] = dmzi_removeToken( self.dmzSlotAtt[ srcSlot ], tok );
	self dmzi_applySlotAttach( srcSlot );
	self dmzi_recountEquippedAttach();
	self dmzi_updateGearScore();
	self iPrintLn( "Moved " + level.dmzAttachNames[ attIdx ] + " to " + dstW );
}

dmzi_dropAmmoBucket( bucket )
{
	self dmzi_syncSlotsFromHeld();
	dropped = 0;
	for ( s = 0; s < 2; s++ )
	{
		w = self.dmzSlots[ s ];
		if ( w == "" || dmzi_ammoBucketForWeapon( w ) != bucket )
			continue;
		stock = self getWeaponAmmoStock( w );
		if ( stock <= 0 )
			continue;
		take = int( stock / 2 );
		if ( take < 1 )
			take = stock;
		self setWeaponAmmoStock( w, stock - take );
		dropped += take;
	}
	if ( dropped <= 0 )
		return;
	item = dmzi_spawnDroppedItem( dmzi_dropOrigin( self ), "ammo", self );
	if ( isDefined( item ) )
		item.dmzAmmoBucket = bucket;
	self iPrintLn( "Dropped " + bucket + " ammo (" + dropped + ")" );
}

dmzi_menuDropItem( slotType, lootRow, wepRow, ammoType )
{
	if ( slotType == 1 )
	{
		w = dmzi_weaponBaseFromLootRow( lootRow );
		s = self dmzi_findWeaponSlot( w );
		if ( s >= 0 )
			self dmzi_dropWeaponSlot( s, false );
		return;
	}
	if ( slotType == 2 )
	{
		w = dmzi_weaponBaseFromLootRow( wepRow );
		attIdx = dmzi_attachIdxFromLootRow( lootRow );
		s = self dmzi_findWeaponSlot( w );
		if ( s >= 0 && attIdx >= 0 )
		{
			tok = level.dmzAttachTokens[ attIdx ];
			if ( dmzi_hasToken( self.dmzSlotAtt[ s ], tok ) )
			{
				self.dmzSlotAtt[ s ] = dmzi_removeToken( self.dmzSlotAtt[ s ], tok );
				self dmzi_applySlotAttach( s );
				item = dmzi_spawnDroppedItem( dmzi_dropOrigin( self ), "attach", self );
				if ( isDefined( item ) )
					item.dmzAttachIdx = attIdx;
				self dmzi_recountEquippedAttach();
				self dmzi_updateGearScore();
				self iPrintLn( "Dropped " + level.dmzAttachNames[ attIdx ] );
			}
		}
		return;
	}
	if ( slotType == 3 )
	{
		attIdx = dmzi_attachIdxFromLootRow( lootRow );
		for ( b = 0; b < 3; b++ )
		{
			if ( self.dmzAttachBag[ b ] == attIdx )
			{
				self.dmzAttachBag[ b ] = -1;
				self dmzi_syncAttachBagSlot( b );
				item = dmzi_spawnDroppedItem( dmzi_dropOrigin( self ), "attach", self );
				if ( isDefined( item ) )
					item.dmzAttachIdx = attIdx;
				self dmzi_updateGearScore();
				self iPrintLn( "Dropped " + level.dmzAttachNames[ attIdx ] );
				return;
			}
		}
		return;
	}
	dmzi_menuDropOther( slotType, lootRow, ammoType );
}

dmzi_menuDropOther( slotType, lootRow, ammoType )
{
	if ( slotType == 4 )
	{
		perk = tableLookupByRow( "mp/dmzLoot.csv", lootRow, 0 );
		if ( isDefined( perk ) && perk != "" && self hasPerk( perk ) )
		{
			self unsetPerk( perk );
			if ( self.dmzPerkCount > 0 )
				self.dmzPerkCount--;
			item = dmzi_spawnDroppedItem( dmzi_dropOrigin( self ), "perk", self );
			if ( isDefined( item ) )
				item.dmzPerk = perk;
			self dmzi_updateGearScore();
			self iPrintLn( "Dropped perk " + perk );
		}
		return;
	}
	if ( slotType == 5 )
	{
		if ( self.dmzHealthPacks > 0 )
		{
			self.dmzHealthPacks--;
			self codol_dmzsetbagslot( 14, self.dmzHealthPacks );
			item = dmzi_spawnDroppedItem( dmzi_dropOrigin( self ), "health", self );
			if ( isDefined( item ) )
				item.dmzHeal = 50;
			self iPrintLn( "Dropped Medkit" );
		}
		return;
	}
	if ( slotType == 6 )
	{
		self dmzi_dropAmmoBucket( ammoType );
		return;
	}
	if ( slotType == 7 )
		self dmzi_dropOffhand( "lethal", false );
	else if ( slotType == 8 )
		self dmzi_dropOffhand( "tactical", false );
}

dmzi_watchInventoryMenu()
{
	if ( self isBot() )
		return;
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( !isDefined( menu ) || menu != "dmz_loadout_drag" )
			continue;
		if ( !isAlive( self ) || self.sessionstate != "playing" )
			continue;
		parts = strTok( response, "_" );
		if ( parts.size < 5 )
			continue;
		op = int( parts[0] );
		a1 = int( parts[1] );
		a2 = int( parts[2] );
		a3 = int( parts[3] );
		a4 = parts[4];
		if ( op == 1 )
			self dmzi_menuEquipAttach( a1, a2 );
		else if ( op == 2 )
			self dmzi_menuDetachAttach( a1, a2 );
		else if ( op == 3 )
			self dmzi_menuMoveAttach( a1, a2, a3 );
		else if ( op == 4 )
			self dmzi_menuDropItem( a1, a2, a3, a4 );
	}
}

dmzi_dropAllOnDeath()
{
	self dmzi_clearPrompt();
	self dmzi_syncSlotsFromHeld();
	for ( s = 0; s < 2; s++ )
	{
		if ( self.dmzSlots[ s ] != "" )
			self dmzi_dropWeaponSlot( s, true );
	}
	if ( isDefined( self.dmzHealthPacks ) && self.dmzHealthPacks > 0 )
	{
		item = dmzi_spawnDroppedItem( self.origin + ( 24, 0, 4 ), "health", undefined );
		if ( isDefined( item ) )
			item.dmzHeal = 50;
	}
	if ( isDefined( self.dmzArmor ) && self.dmzArmor >= 40 )
	{
		item = dmzi_spawnDroppedItem( self.origin + ( -24, 0, 4 ), "armor", undefined );
		if ( isDefined( item ) )
			item.dmzArmorTier = self.dmzArmor;
	}
}

dmzi_updateGearScore()
{
	score = 0;
	if ( isDefined( self.dmzArmor ) && self.dmzArmor > 0 )
		score += int( self.dmzArmor * 3 );
	if ( isDefined( self.dmzPerkCount ) )
		score += self.dmzPerkCount * 100;
	if ( isDefined( self.dmzAttachCount ) )
		score += self.dmzAttachCount * 100;
	if ( isDefined( self.dmzEquippedAttach ) )
		score += self.dmzEquippedAttach * 120;
	if ( isDefined( self.dmzLethal ) && self.dmzLethal != "none" )
		score += 75;
	if ( isDefined( self.dmzTactical ) && self.dmzTactical != "none" )
		score += 75;
	foreach ( held in self getWeaponsListPrimaries() )
	{
		cls = weaponClass( held );
		if ( cls == "pistol" )
			score += 150;
		else if ( cls == "smg" || cls == "spread" )
			score += 450;
		else
			score += 650;
	}
	self codol_setzmscorestat( 3, score );
	if ( !self isBot() )
		self codol_dmzrefreshloadouts();
}
