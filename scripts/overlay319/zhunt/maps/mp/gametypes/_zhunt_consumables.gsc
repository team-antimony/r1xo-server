// SPDX-License-Identifier: AGPL-3.0-or-later
// The retail table supplies weights, stack limits, duration and effect values.
initPlayer()
{
	self.zhunt.consumables = [];
	self.zhunt.buffs = [];
	self.zhunt.consumable_busy = false;
	self thread input();
}

giveRandom()
{
	choices = [];
	total = 0;
	for ( id = 1; id <= 13; id++ )
	{
		weight = int( tableLookup( "mp/zhunt_consumables.csv", 0, id, 1 ) );
		cap = int( tableLookup( "mp/zhunt_consumables.csv", 0, id, 6 ) );
		count = self.zhunt.consumables[id];
		if ( !isDefined( count ) )
			count = 0;
		if ( weight <= 0 || cap <= count )
			continue;
		entry = spawnStruct();
		entry.id = id;
		entry.start = total;
		total += weight;
		entry.end = total;
		choices[choices.size] = entry;
	}
	if ( total == 0 )
		return false;
	roll = randomInt( total );
	foreach ( entry in choices )
	{
		if ( roll < entry.start || roll >= entry.end )
			continue;
		if ( !isDefined( self.zhunt.consumables[entry.id] ) )
			self.zhunt.consumables[entry.id] = 0;
		self.zhunt.consumables[entry.id]++;
		self.zhunt.selected_consumable = entry.id;
		self equip();
		self notify( "zhunt_consumable_received", entry.id );
		return true;
	}
	return false;
}

equip()
{
	if ( !isDefined( self.zhunt.equipment ) )
		return;
	weapon = self.zhunt.equipment[2];
	if ( isDefined( self.zhunt.selected_consumable ) )
	{
		consumable = tableLookup( "mp/zhunt_consumables.csv", 0, self.zhunt.selected_consumable, 8 );
		// Scripted-use items such as the bottle or spysyringe_mp (bullet offhand)
		// leave the backpack's tactical binding in place; only grenade offhands can
		// occupy setOffhandEquipment slot 2.
		if ( isDefined( consumable ) && consumable != "" && codol_isWeaponMounted( consumable ) &&
			 codol_weaponInventoryType( consumable ) == "offhand" && weaponType( consumable ) == "grenade" )
		{
			weapon = consumable;
			self giveWeapon( weapon );
			self setWeaponAmmoStock( weapon, 0 );
			self setWeaponAmmoClip( weapon, 1 );
		}
	}
	self setOffhandEquipment( self.zhunt.equipment[0], self.zhunt.equipment[1], weapon );
}

input()
{
	self endon( "disconnect" );
	pressed = false;
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished )
	{
		now = self secondaryOffhandButtonPressed();
		if ( now && !pressed && self.sessionstate == "playing" && isDefined( self.zhunt.selected_consumable ) && !self.zhunt.consumable_busy )
			self thread useSelected();
		pressed = now;
		wait( 0.05 );
	}
}

useSelected()
{
	self endon( "disconnect" );
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished || level.zhunt_cinematic || self.sessionstate != "playing" )
		return false;
	id = self.zhunt.selected_consumable;
	if ( !isDefined( self.zhunt.consumables[id] ) || self.zhunt.consumables[id] <= 0 )
		return false;
	self.zhunt.consumable_busy = true;
	if ( id == 1 )
	{
		found = false;
		foreach ( player in level.players )
		{
			if ( isDefined( player.zhunt.dead ) && player.zhunt.dead && !player.zhunt.token_pending )
			{
				player maps\mp\gametypes\_zhunt_player::spawnPlayer( true );
				found = true;
				break;
			}
		}
		if ( !found )
		{
			self.zhunt.consumable_busy = false;
			return false;
		}
	}
	else
		self apply( id );
	self.zhunt.consumables[id]--;
	if ( self.zhunt.consumables[id] == 0 )
	{
		self.zhunt.selected_consumable = undefined;
		for ( i = 1; i <= 13; i++ )
		{
			if ( isDefined( self.zhunt.consumables[i] ) && self.zhunt.consumables[i] > 0 )
			{
				self.zhunt.selected_consumable = i;
				break;
			}
		}
	}
	wait( 0.5 );
	self equip();
	self.zhunt.consumable_busy = false;
	return true;
}

apply( id )
{
	table = "mp/zhunt_consumables.csv";
	if ( tableLookup( table, 0, id, 9 ) == "1" && isDefined( self.primaryWeapon ) && self hasWeapon( self.primaryWeapon ) )
		self giveMaxAmmo( self.primaryWeapon );
	if ( tableLookup( table, 0, id, 10 ) == "1" && isDefined( self.secondaryWeapon ) && self hasWeapon( self.secondaryWeapon ) )
		self giveMaxAmmo( self.secondaryWeapon );
	if ( tableLookup( table, 0, id, 11 ) == "1" )
		self refillEquipment();
	seconds = float( tableLookup( table, 0, id, 7 ) );
	self.zhunt.buffs[id] = getTime() + int( seconds * 1000 );
	heal = tableLookup( table, 0, id, 13 );
	if ( heal != "" )
		self thread healOverTime( id, heal );
	if ( id == 6 )
		self thread runner();
}

refillEquipment()
{
	if ( !isDefined( self.zhunt.equipment ) ) return false;
	utility = self getOffhandEquipment( 2 );
	refilled = self maps\mp\gametypes\_zhunt_equipment::fill( false );
	// Native removal clears the button assignment, even for slot 2.
	if ( refilled )
	{
		if ( utility == "none" )
			utility = self.zhunt.equipment[2];
		self setOffhandEquipment( self.zhunt.equipment[0], self.zhunt.equipment[1], utility );
	}
	return refilled;
}

active( id )
{
	return isDefined( self.zhunt.buffs[id] ) && getTime() < self.zhunt.buffs[id];
}

healOverTime( id, values )
{
	self endon( "disconnect" );
	parts = strTok( values, "|" );
	if ( parts.size != 2 )
		return;
	while ( self active( id ) && self.sessionstate == "playing" && isAlive( self ) && !level.gameEnded )
	{
		self.health = int( min( self.maxhealth, self.health + max( 1, int( self.maxhealth * float( parts[0] ) ) ) ) );
		wait( float( parts[1] ) );
	}
}

runner()
{
	self notify( "zhunt_runner_restart" );
	self endon( "zhunt_runner_restart" );
	self endon( "disconnect" );
	self setMoveSpeedScale( 1 + float( tableLookup( "mp/zhunt_consumables.csv", 0, 6, 12 ) ) );
	while ( self active( 6 ) && self.sessionstate == "playing" && !level.gameEnded )
		wait( 0.1 );
	self setMoveSpeedScale( 1 );
}

damageScale()
{
	if ( self active( 10 ) )
		return 1 + float( tableLookup( "mp/zhunt_consumables.csv", 0, 10, 14 ) );
	return 1;
}

receivedScale()
{
	if ( self active( 11 ) )
		return float( tableLookup( "mp/zhunt_consumables.csv", 0, 11, 15 ) );
	return 1;
}

cashScale()
{
	if ( self active( 13 ) )
		return 1 + float( tableLookup( "mp/zhunt_consumables.csv", 0, 13, 16 ) );
	if ( self active( 12 ) )
		return 1 + float( tableLookup( "mp/zhunt_consumables.csv", 0, 12, 16 ) );
	return 1;
}
