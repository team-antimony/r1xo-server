// Profile backpack perks for Zombies. Native slots publish both C1 perk IDs
// and table-driven ability effects; do not import the multiplayer gametype.
// SPDX-License-Identifier: AGPL-3.0-or-later

PERK_TABLE = "mp/coPerkStatsTable.csv";

init()
{
	maps\mp\gametypes\_zombiemode_scavenger::init();
	maps\mp\gametypes\_zombiemode_weakpoints::init();
	if ( getDvar( "scr_game_perks" ) == "" )
		setDvar( "scr_game_perks", 1 );
	level.zm_loadout_perk_defs = [];
	// Build1649370 ZM-eligible buyable passives only; exclude PvP-only / unbuyable
	// radar, killstreak, and tactical-immunity perks (e.g. blindeye, engineer, ghost).
	level.zm_reward_perk_names = strTok(
		"specialty_flakjacket specialty_hardline specialty_lightweight specialty_medic " +
		"specialty_fasthands specialty_scavenger specialty_toughness " +
		"specialty_dexterity specialty_marathon specialty_siderollingexpert", " " );
	level.zm_effect_icon_defs = [];
	for ( row = 0; row < 256; row++ )
	{
		name = tableLookupByRow( PERK_TABLE, row, 1 );
		if ( name == "" )
			break;
		slot = tableLookupByRow( PERK_TABLE, row, 5 );
		// Potion rows have no native perk slot, but carry the original HUD art.
		if ( slot == "no_slot" && getSubStr( name, 0, 17 ) == "specialty_zombie_" )
		{
			effect = spawnStruct();
			effect.key = getSubStr( name, 17, name.size );
			effect.icon = tableLookupByRow( PERK_TABLE, row, 3 );
			if ( effect.icon != "" )
			{
				precacheShader( effect.icon );
				level.zm_effect_icon_defs[ level.zm_effect_icon_defs.size ] = effect;
			}
		}
		if ( slot != "perk1" && slot != "perk2" && slot != "perk3" &&
		     slot != "upgrade1" && slot != "upgrade2" && slot != "upgrade3" )
			continue;
		info = spawnStruct();
		info.slot = slot;
		info.icon = tableLookupByRow( PERK_TABLE, row, 3 );
		info.label = tableLookupIString( PERK_TABLE, 1, name, 2 );
		if ( info.icon != "" )
			precacheShader( info.icon );
		precacheString( info.label );
		level.zm_loadout_perk_defs[ name ] = info;
	}
	level thread cleanup_on_end();
}

// Free-drink drops finish the vending effects first, then add base passives.
// Keep rewards separate from the selected bag so a later bag change preserves
// them. Pro upgrades are earned through the existing backpack/challenge path.
give_random_reward_perk()
{
	if ( !getDvarInt( "scr_game_perks" ) )
		return undefined;
	candidates = [];
	foreach ( name in level.zm_reward_perk_names )
	{
		info = level.zm_loadout_perk_defs[ name ];
		if ( !isDefined( info ) || ( info.slot != "perk1" && info.slot != "perk2" && info.slot != "perk3" ) )
			continue;
		if ( !self maps\mp\gametypes\_zombiemode_perks::has_perk( name ) )
			candidates[ candidates.size ] = name;
	}
	if ( candidates.size < 1 )
		return undefined;
	name = candidates[ randomInt( candidates.size ) ];
	self setPerk( name );
	if ( !isDefined( self.zm_reward_perks ) || self.zm_reward_perks.size < 1 )
	{
		self.zm_reward_perks = [];
		self thread reward_perks_think();
	}
	self.zm_reward_perks[ self.zm_reward_perks.size ] = name;
	self refresh_effect_icons();
	return name;
}

has_backpack_perk( name )
{
	if ( isDefined( self.zm_backpack_perks ) )
	{
		foreach ( pair in self.zm_backpack_perks )
		{
			if ( pair[ 0 ] == name || pair[ 1 ] == name )
				return true;
		}
	}
	return false;
}

give_hardline_battery()
{
	if ( !self hasPerk( "specialty_hardline" ) )
		return;

	unit = maps\mp\gametypes\_zombiemode_rules::battery_energy_unit();
	capacity = maps\mp\gametypes\_zombiemode_rules::battery_energy_capacity();
	energy = self.zombieenergy + unit;
	if ( energy > capacity )
		energy = capacity;
	self.zombieenergy = energy;
}

reward_perks_think()
{
	self endon( "disconnect" );
	self waittill( "death" );
	foreach ( name in self.zm_reward_perks )
	{
		if ( !self has_backpack_perk( name ) && self hasPerk( name ) )
			self unsetPerk( name );
	}
	self.zm_reward_perks = [];
	self refresh_effect_icons();
}

// Resolve a stored Pro selection into its base and upgrade, just as the MP
// loadout does. Validate the base slot without MP-only marketplace filtering:
// specialty_*_zm are legitimate Zombies backpack choices.
grant_pair( name, slot )
{
	pair = [];
	pair[ 0 ] = "specialty_null";
	pair[ 1 ] = "specialty_null";
	if ( !getDvarInt( "scr_game_perks" ) )
		return pair;
	if ( !isDefined( name ) || !isDefined( level.zm_loadout_perk_defs[ name ] ) )
		return pair;
	info = level.zm_loadout_perk_defs[ name ];
	// Positions 4..6 are extra choices, not perk4/deathstreak categories.
	// Resolve their colour from the mounted row, retaining strict first-three
	// validation and the same base/Pro expansion for every backpack position.
	if ( slot > 3 )
		slot = int( getSubStr( info.slot, info.slot.size - 1, info.slot.size ) );
	if ( info.slot == "perk" + slot )
	{
		pair[ 0 ] = name;
		upgrade = tableLookup( PERK_TABLE, 1, name, 8 );
		if ( isDefined( level.zm_loadout_perk_defs[ upgrade ] ) &&
		     level.zm_loadout_perk_defs[ upgrade ].slot == "upgrade" + slot )
		{
			challenge = tableLookup( PERK_TABLE, 1, name, 13 );
			tier = int( tableLookup( PERK_TABLE, 1, name, 14 ) );
			if ( challenge != "" && tier > 0 && !self.isbot )
			{
				state = self codol_tryChallengeState( challenge );
				if ( isDefined( state ) && state > tier )
					pair[ 1 ] = upgrade;
			}
		}
		return pair;
	}
	if ( info.slot != "upgrade" + slot )
		return pair;
	for ( row = 0; row < 256; row++ )
	{
		base = tableLookupByRow( PERK_TABLE, row, 1 );
		if ( base == "" )
			break;
		if ( tableLookupByRow( PERK_TABLE, row, 5 ) == "perk" + slot &&
		     tableLookupByRow( PERK_TABLE, row, 8 ) == name )
		{
			pair[ 0 ] = base;
			pair[ 1 ] = name;
			return pair;
		}
	}
	return pair;
}

give( index )
{
	// Read and validate before mutating anything. Empty/invalid weapon bags
	// never reach here, so a refused bag retains its current skills and HUD.
	next = [];
	seen = [];
	count = 3;
	if ( codol_weaponRecipeVersion() == 2 )
		count = 6;
	for ( slot = 0; slot < count; slot++ )
	{
		pair = self grant_pair( self codol_getLoadoutPerk( index, slot ), slot + 1 );
		for ( part = 0; part < pair.size; part++ )
		{
			perk = pair[ part ];
			if ( perk == "specialty_null" )
				continue;
			if ( isDefined( seen[ perk ] ) )
				pair[ part ] = "specialty_null";
			else
				seen[ perk ] = true;
		}
		next[ slot ] = pair;
	}
	if ( isDefined( self.zm_reward_perks ) )
	{
		foreach ( perk in self.zm_reward_perks )
			self unsetPerk( perk );
	}
	if ( isDefined( self.zm_backpack_perks ) )
	{
		foreach ( previous in self.zm_backpack_perks )
		{
			foreach ( perk in previous )
			{
				// Only remove previous selections the player still owns.
				if ( perk != "specialty_null" && self hasPerk( perk ) )
					self unsetPerk( perk );
			}
		}
	}
	self.zm_backpack_perks = next;
	for ( slot = 0; slot < next.size; slot++ )
	{
		pair = next[ slot ];
		foreach ( perk in pair )
		{
			if ( perk != "specialty_null" )
			{
				if ( slot < 3 )
					self setPerk( perk );
				else
					self setPerk( perk );
			}
		}
	}
	if ( getDvarInt( "scr_game_perks" ) && isDefined( self.zm_reward_perks ) )
	{
		foreach ( perk in self.zm_reward_perks )
			self setPerk( perk );
	}
	self show();
	message = "CoDOL zm backpack perks: class " + index + " slots";
	for ( slot = 0; slot < next.size; slot++ )
		message += " [" + next[ slot ][ 0 ] + "]";
	codolPrintLn( message );
}

// Refresh the persistent skill cluster beside the bottom-right weapon HUD.
// Do not create the left-side spawn preview of passive names and icons.
show()
{
	self notify( "zm_backpack_perk_hud_replaced" );
	self clear_preview();
	self.zm_skill_hud_hidden = false;
	self.zm_backpack_perk_hud = [];
	self thread hide_on_death();
	self refresh_effect_icons();
}

// Share one acquisition order for backpack passives and active drinks. Keep
// surviving skills in order; newly owned skills extend the cluster to the left.
// Read actual effect ownership, never an earned but undrunk reward charge.
refresh_effect_icons()
{
	self clear_persistent_icons();
	if ( isDefined( level.zm_perk_hud_ended ) ||
	     ( isDefined( self.zm_skill_hud_hidden ) && self.zm_skill_hud_hidden ) ||
	     !isDefined( level.zm_effect_icon_defs ) )
		return;
	owned = [];
	available = [];
	if ( isDefined( self.zm_backpack_perks ) )
	{
		for ( slot = 0; slot < self.zm_backpack_perks.size; slot++ )
		{
			pair = self.zm_backpack_perks[ slot ];
			name = pair[ 0 ];
			if ( pair[ 1 ] != "specialty_null" )
				name = pair[ 1 ];
			if ( name == "specialty_null" )
				continue;
			info = level.zm_loadout_perk_defs[ name ];
			if ( info.icon == "" )
				continue;
			entry = spawnStruct();
			entry.id = "backpack:" + name;
			entry.icon = info.icon;
			entry.backpack = true;
			owned[ entry.id ] = entry;
			available[ available.size ] = entry.id;
		}
	}
	if ( isDefined( self.zm_reward_perks ) )
	{
		foreach ( name in self.zm_reward_perks )
		{
			if ( self has_backpack_perk( name ) || !self hasPerk( name ) )
				continue;
			info = level.zm_loadout_perk_defs[ name ];
			if ( info.icon == "" )
				continue;
			entry = spawnStruct();
			entry.id = "backpack:" + name;
			entry.icon = info.icon;
			entry.backpack = true;
			owned[ entry.id ] = entry;
			available[ available.size ] = entry.id;
		}
	}
	foreach ( info in level.zm_effect_icon_defs )
	{
		key = info.key;
		popkey = key;
		if ( key == "additionalprimaryweapon" )
			popkey = "additionalprimary";
		active = false;
		if ( isDefined( self.perkpop_active ) && isDefined( self.perkpop_active[ popkey ] ) && self.perkpop_active[ popkey ] )
			active = true;
		if ( isDefined( self.zm_perks ) && isDefined( self.zm_perks[ "specialty_" + key ] ) && self.zm_perks[ "specialty_" + key ] )
			active = true;
		if ( !active )
			continue;
		entry = spawnStruct();
		entry.id = "effect:" + key;
		entry.icon = info.icon;
		entry.backpack = false;
		owned[ entry.id ] = entry;
		available[ available.size ] = entry.id;
	}
	order = [];
	retained = [];
	if ( isDefined( self.zm_skill_icon_order ) )
	{
		for ( index = 0; index < self.zm_skill_icon_order.size; index++ )
		{
			id = self.zm_skill_icon_order[ index ];
			if ( !isDefined( owned[ id ] ) )
				continue;
			order[ order.size ] = id;
			retained[ id ] = true;
		}
	}
	for ( index = 0; index < available.size; index++ )
	{
		id = available[ index ];
		if ( isDefined( retained[ id ] ) )
			continue;
		order[ order.size ] = id;
		retained[ id ] = true;
	}
	self.zm_skill_icon_order = order;
	for ( index = 0; index < order.size; index++ )
	{
		entry = owned[ order[ index ] ];
		// Equal 32-unit diamonds, staggered like the original passive cluster.
		// Oldest is nearest the weapon; every new icon goes further left.
		h = self hud_element( -192 - index * 14, -59 - ( index % 2 ) * 13, true );
		h setShader( entry.icon, 32, 32 );
		if ( entry.backpack )
			self.zm_backpack_perk_icons[ self.zm_backpack_perk_icons.size ] = h;
		else
			self.zm_effect_icons[ self.zm_effect_icons.size ] = h;
	}
}

clear_effect_icons()
{
	if ( isDefined( self.zm_effect_icons ) )
	{
		foreach ( icon in self.zm_effect_icons )
		{
			if ( isDefined( icon ) )
				icon destroy();
		}
	}
	self.zm_effect_icons = [];
}

hud_element( x, y, corner )
{
	h = newClientHudElem( self );
	h.horzAlign = "left";
	h.vertAlign = "bottom";
	h.alignX = "left";
	h.alignY = "top";
	h.x = x;
	h.y = y;
	h.alpha = 1;
	h.foreground = true;
	h.hidewheninmenu = true;
	// Damage numbers reserve 30 current elements before the player spawns.
	// Use the independent archival bank for the persistent HUD;
	// script objects beyond the 31-element current cap never reach the client.
	h.archived = true;
	if ( isDefined( corner ) && corner )
	{
		h.horzAlign = "right_adjustable";
		h.vertAlign = "bottom_adjustable";
	}
	else
		self.zm_backpack_perk_hud[ self.zm_backpack_perk_hud.size ] = h;
	return h;
}

clear_hud()
{
	self clear_preview();
	self.zm_skill_hud_hidden = true;
	self.zm_skill_icon_order = [];
	self clear_persistent_icons();
}

clear_persistent_icons()
{
	self clear_effect_icons();
	if ( isDefined( self.zm_backpack_perk_icons ) )
	{
		foreach ( icon in self.zm_backpack_perk_icons )
		{
			if ( isDefined( icon ) )
				icon destroy();
		}
	}
	self.zm_backpack_perk_icons = [];
}

clear_preview()
{
	if ( isDefined( self.zm_backpack_perk_hud ) )
	{
		foreach ( h in self.zm_backpack_perk_hud )
		{
			if ( isDefined( h ) )
				h destroy();
		}
	}
	self.zm_backpack_perk_hud = [];
}

hide_on_death()
{
	self endon( "disconnect" );
	self endon( "zm_backpack_perk_hud_replaced" );
	self waittill( "death" );
	self clear_hud();
	self notify( "zm_backpack_perk_hud_replaced" );
}

cleanup_on_end()
{
	level waittill( "end_game" );
	level.zm_perk_hud_ended = true;
	players = getPlayers();
	foreach ( player in players )
	{
		player notify( "zm_backpack_perk_hud_replaced" );
		player clear_hud();
	}
}

// Server-side defensive modifiers are normally consumed by MP's damage
// callback; Zombies has its own callback and must apply them before its cap.
damage_override( damage, meansofdeath )
{
	scale = undefined;
	if ( meansofdeath == "MOD_FALLING" )
		scale = self getSelectedPerkModifierValue( "modFallDamageScale" );
	else if ( meansofdeath == "MOD_EXPLOSIVE" || maps\mp\gametypes\_zombiemode::is_capped_explosive_mod( meansofdeath ) )
		scale = self getSelectedPerkModifierValue( "modArmorExplosiveDamageScale" );
	if ( isDefined( scale ) )
		return int( damage * scale );
	return damage;
}

revive_time( duration )
{
	rate = self getSelectedPerkModifierValue( "modReviveRate" );
	if ( isDefined( rate ) && rate > 0 )
		return duration / rate;
	return duration;
}
