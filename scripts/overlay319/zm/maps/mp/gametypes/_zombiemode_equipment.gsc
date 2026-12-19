// zm character equipment: the loadout each Cyborg carries, and the registry
// the item modules hook into.
//
// Legacy C1 characters use a fixed kit. Build164 profile backpacks override
// the three offhands, while portraits and perk pops still use this roster.
// MEASURED: the mounted
// mp/cyborgclasstable.csv (dumped live with scr_codol_equiptest "table",
// 2026-09-24; the same rows alpha0022 catalogue/zm_characters.py extracts)
// has one row per character:
//
//   0 key | 1 code | 2 sex | 3 head | 4 portrait | 5 pistol | 6 (unused)
//   | 7 lethal | 8 special | 9 trap | 10 perkpop a | 11 perkpop b
//
//   zm1 lb    m1911_zm    semtex_grenade_zm teleporter_zm          trap_shock_zm
//   zm2 danby m1911dw_zm  money_ball_zm     zombie_cymbal_monkey   trap_freeze_zm
//   zm3 hh    m1911_zm    bouncingbetty_zm  zombie_black_hole_bomb trap_fire_zm
//   zm4 lg    m1911_zm    money_ball_zm     revive_knife_zm        trap_shrink_zm
//
// Several cells carry stray tabs and spaces in the shipped table; every cell
// is trimmed.  The row is the one codol_getZombieCharacter() returns for the
// player's profile (the head C1 composes); a player with no roster character
// (a test client has no profile) takes row 0, which C1 treats as the first
// core character.
//
// THE THREE OFFHANDS ARE C1's THREE OFFHAND SLOTS.  setOffhandEquipment arms
// lethal / tactical / equipment, fired by the frag (0x4000), special (0x8000)
// and equipment (0x10000) buttons (codol_weapon_state.c
// CODOL_OFFHAND_BUTTON_*).  Every special and trap weapon above is offhand
// class 2 and every lethal class 1 or 5 (codol_checkweapon, 2026-09-24), so
// lethal goes to slot 0, the special to slot 1 and the trap to slot 2.
//
// Perk pops (columns 10/11) are not offhands: they are the zombies
// "survival streak" rewards (PERKS_PERKPOP_ZM, and they have their own rows
// with a cost in mp/coKillstreakStatsTable.csv).  _zombiemode_perkpops owns
// them; this file only records the two names.
//
// ITEM MODULES register a grenade_fire callback per weapon:
//   maps\mp\gametypes\_zombiemode_equipment::register_equipment( weapon, ::cb );
// cb runs as  <grenade> thread [[ cb ]]( <player>, <weapon> )  on the
// engine's own "grenade_fire" for that weapon, so no module watches the
// player itself.

#include maps\mp\gametypes\_zombiemode_utility;

ROSTER_TABLE = "mp/cyborgclasstable.csv";

// Callback_StartGameType, which is this server's precache window.
init()
{
	if ( !isDefined( level.zombie_equipment_callbacks ) )
		level.zombie_equipment_callbacks = [];
	level.zombie_roster = [];
	level.zombie_roster_order = [];

	for ( row = 0; row < 16; row++ )
	{
		key = trim( tableLookupByRow( ROSTER_TABLE, row, 0 ) );
		if ( key == "" )
			break;

		info = spawnStruct();
		info.key = key;
		info.portrait = resolve_portrait( trim( tableLookupByRow( ROSTER_TABLE, row, 4 ) ) );
		info.pistol = resolve_item( trim( tableLookupByRow( ROSTER_TABLE, row, 5 ) ) );
		info.lethal = resolve_item( trim( tableLookupByRow( ROSTER_TABLE, row, 7 ) ) );
		info.special = resolve_item( trim( tableLookupByRow( ROSTER_TABLE, row, 8 ) ) );
		info.trap = resolve_item( trim( tableLookupByRow( ROSTER_TABLE, row, 9 ) ) );
		info.perkpops = [];
		for ( col = 10; col <= 11; col++ )
		{
			name = trim( tableLookupByRow( ROSTER_TABLE, row, col ) );
			if ( name != "" && name != "none" )
				info.perkpops[ info.perkpops.size ] = name;
		}

		level.zombie_roster[ key ] = info;
		level.zombie_roster_order[ level.zombie_roster_order.size ] = key;
		codolprintln( "CoDOL zm equipment: " + key + " portrait " + describe( info.portrait ) +
			" pistol " + describe( info.pistol ) +
			" lethal " + describe( info.lethal ) + " special " + describe( info.special ) +
			" trap " + describe( info.trap ) );
	}

	if ( level.zombie_roster_order.size == 0 )
		codolprintln( "CoDOL zm equipment: " + ROSTER_TABLE + " has no rows; players keep the default kit" );

	level thread on_player_connect();
}

// strTok drops every separator, so a cell of tabs and spaces around one token
// comes back as that token.
trim( value )
{
	if ( !isDefined( value ) )
		return "";
	tokens = strTok( value, " \t" );
	if ( tokens.size == 0 )
		return "";
	return tokens[ 0 ];
}

// Column 4 is the character's HUD portrait (hud_character_lubu, _cowboy,
// _punk, _sarge; common_gametype_zm).  C1's zombies player HUD (0x00460590)
// draws the LOCAL player's portrait from playerState 0x540, which only
// SetClientMaterial( "head_icon_self", ... ) writes, and every OTHER player's
// from that player's entity head icon (es+0xa0, i.e. self.headicon).  With
// neither set it falls back to its built-in hud_character_soldier - the one
// generic icon every player had.  C1 skips the over-the-head draw of head
// icons in a "zm" gametype (0x0045aeb6), so the head icon is only the portrait
// here.  Both precaches belong to this precache window.
resolve_portrait( name )
{
	if ( name == "" || name == "none" )
		return undefined;
	precacheShader( name );
	precacheHeadIcon( name );
	return name;
}

// A name that is not a loaded weapon on this map is left out of the kit
// rather than given as a weapon the client cannot draw.
// codoMP_319 COPY (scripts/overlay319/zm): the roster names the 1.1.1.13 guns
// (m1911_zm, semtex_grenade_zm ...), which no 3.19 client has: the pistol was
// handed out as weapon 0 (empty hands, live 2026-11-18).  Names go through
// _zombiemode_weapons::zm319_weapon into 3.19 guns, and a name the client does
// not number (m1911dw_zm, money_ball_zm) is left out of the kit, so the level's
// own start weapon is used.
resolve_item( name )
{
	if ( name == "" || name == "none" )
		return undefined;
	name = maps\mp\gametypes\_zombiemode_weapons::zm319_weapon( name );
	// A missing name resolves to defaultweapon_mp with a nonzero index.
	// Admit the actual mounted identity before precaching or giving a kit item.
	if ( codol_isWeaponMounted( name ) )
	{
		precacheItem( name );
		return name;
	}
	codolprintln( "CoDOL zm equipment: " + name + " is not loaded on this map" );
	return undefined;
}

describe( name )
{
	if ( !isDefined( name ) )
		return "-";
	return name;
}

register_equipment( weapon, callback )
{
	if ( !isDefined( level.zombie_equipment_callbacks ) )
		level.zombie_equipment_callbacks = [];
	level.zombie_equipment_callbacks[ weapon ] = callback;
}

// self = player.  The roster entry for this player's character.
character_info()
{
	if ( !isDefined( level.zombie_roster_order ) || level.zombie_roster_order.size == 0 )
		return undefined;

	key = self codol_getZombieCharacter();
	if ( isDefined( key ) && isDefined( level.zombie_roster[ key ] ) )
		return level.zombie_roster[ key ];

	return level.zombie_roster[ level.zombie_roster_order[ 0 ] ];
}

// self = player.  The character's pistol, or undefined to keep the default.
character_pistol()
{
	info = self character_info();
	if ( !isDefined( info ) )
		return undefined;
	return info.pistol;
}

// Profile names share MP's equipment naming contract, including _zm names.
// Check the mounted definition before giveWeapon can abort the spawn thread.
profile_item( index, member )
{
	item = self codol_getLoadoutItem( index, member );
	if ( item == "" || item == "none" || item == "specialty_null" )
		return undefined;
	if ( codol_isWeaponMounted( item ) )
		return item;
	weapon = item;
	if ( !isSubStr( item, "_mp" ) && !isSubStr( item, "_zm" ) )
		weapon = item + "_mp";
	if ( codol_isWeaponMounted( weapon ) )
		return weapon;
	codolPrintLn( "CoDOL zm equipment: class " + index + " " + member + " [" + item + "] has no weapon; skipped" );
	return undefined;
}

remove_equipment( weapon )
{
	if ( isDefined( weapon ) && self hasWeapon( weapon ) )
		self takeWeapon( weapon );
}

give_equipment_ammo( weapon )
{
	if ( self maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( weapon ) )
		return;
	protected_ammo = self maps\mp\gametypes\_zombiemode_weapons::capture_box_ammo();
	if ( is_true( self.zombie_profile_equipment ) )
	{
		// One equipped backpack item is one use, not the WeaponDef's startAmmo
		// (often two). Clear reserve ammo as well so it cannot add hidden uses.
		self setWeaponAmmoStock( weapon, 0 );
		self setWeaponAmmoClip( weapon, 1 );
	}
	else
		self giveStartAmmo( weapon );
	self maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
}

// self = player. An index selects profile equipment, including empty slots.
// Without one, test clients/legacy recipes retain the roster's fixed kit.
give_character_loadout( index )
{
	info = self character_info();
	if ( !isDefined( info ) && !isDefined( index ) )
		return;

	// Bag changes must remove the previous offhands, including empty slots.
	self remove_equipment( self.zombie_lethal );
	self remove_equipment( self.zombie_special );
	self remove_equipment( self.zombie_trap );
	if ( isDefined( info ) )
	{
		self.zombie_character = info.key;
		self publish_portrait( info );
		self.zombie_perkpop_names = info.perkpops;
	}
	self.zombie_profile_equipment = isDefined( index );
	if ( self.zombie_profile_equipment )
	{
		self.zombie_lethal = self profile_item( index, "lethal" );
		// Profile tactical/special order differs from +smoke/+tact order.
		self.zombie_special = self profile_item( index, "special" );
		self.zombie_trap = self profile_item( index, "tactical" );
	}
	else
	{
		self.zombie_lethal = info.lethal;
		self.zombie_special = info.special;
		self.zombie_trap = info.trap;
	}

	slots = [];
	slots[ 0 ] = "none";
	slots[ 1 ] = "none";
	slots[ 2 ] = "none";

	if ( isDefined( self.zombie_lethal ) )
	{
		self giveWeapon( self.zombie_lethal );
		self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( self.zombie_lethal, false );
		if ( self.zombie_profile_equipment )
			self give_equipment_ammo( self.zombie_lethal );
		else
			self setWeaponAmmoClip( self.zombie_lethal, 0 );
		slots[ 0 ] = self.zombie_lethal;
	}
	if ( isDefined( self.zombie_special ) )
	{
		self giveWeapon( self.zombie_special );
		self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( self.zombie_special, false );
		self give_equipment_ammo( self.zombie_special );
		slots[ 1 ] = self.zombie_special;
	}
	if ( isDefined( self.zombie_trap ) )
	{
		self giveWeapon( self.zombie_trap );
		self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( self.zombie_trap, false );
		self give_equipment_ammo( self.zombie_trap );
		slots[ 2 ] = self.zombie_trap;
	}

	self setOffhandEquipment( slots[ 0 ], slots[ 1 ], slots[ 2 ] );
}

// A bought consumable replaces only its own offhand slot: three traps or one bomb.
// Track the slot and box origin so free ammo cannot add charges.
give_box_equipment( weapon, kind )
{
	self maps\mp\gametypes\_zombiemode_box_return::remember_equipment( weapon, kind );
	protected_ammo = self maps\mp\gametypes\_zombiemode_weapons::capture_box_ammo( weapon );
	if ( kind == "special" )
	{
		if ( isDefined( self.zombie_special ) && self.zombie_special != weapon )
			self remove_equipment( self.zombie_special );
		self.zombie_special = weapon;
	}
	else
	{
		if ( isDefined( self.zombie_trap ) && self.zombie_trap != weapon )
			self remove_equipment( self.zombie_trap );
		self.zombie_trap = weapon;
	}
	self giveWeapon( weapon );
	self maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( weapon, true );
	// Clip-only offhands alias the stock getter/setter to the same clip pool.
	// Clear first, then set the charges; stock reads report that same pool.
	charges = 1;
	if ( kind == "trap" )
		charges = 3;
	self setWeaponAmmoStock( weapon, 0 );
	self setWeaponAmmoClip( weapon, charges );
	self maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
	self publish_offhand_slots();
}

publish_offhand_slots()
{
	slots = [];
	slots[ 0 ] = "none";
	slots[ 1 ] = "none";
	slots[ 2 ] = "none";
	if ( isDefined( self.zombie_lethal ) )
		slots[ 0 ] = self.zombie_lethal;
	if ( isDefined( self.zombie_special ) )
		slots[ 1 ] = self.zombie_special;
	if ( isDefined( self.zombie_trap ) )
		slots[ 2 ] = self.zombie_trap;
	self setOffhandEquipment( slots[ 0 ], slots[ 1 ], slots[ 2 ] );
}

// self = player.  The character's HUD portrait: the local player's from
// playerState 0x540, everyone else's from this player's head icon.  Both live
// in state ClientSpawn clears, so this runs on every spawn.
publish_portrait( info )
{
	if ( !isDefined( info.portrait ) )
		return;
	self.headicon = info.portrait;
	self.headiconteam = "none";
	self setClientMaterial( "head_icon_self", info.portrait );
}

// self = player.  This player's lethal, or the level default when the
// character has none (T5's single level-wide lethal).
lethal_grenade()
{
	if ( is_true( self.zombie_profile_equipment ) )
		return self.zombie_lethal;
	if ( isDefined( self.zombie_lethal ) )
		return self.zombie_lethal;
	return level.zombie_lethal_grenade;
}

on_player_connect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread watch_equipment_fire();
	}
}

watch_equipment_fire()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "grenade_fire", grenade, weapon );
		if ( !isDefined( grenade ) || !isDefined( weapon ) )
			continue;
		if ( !isDefined( level.zombie_equipment_callbacks[ weapon ] ) )
			continue;
		grenade thread [[ level.zombie_equipment_callbacks[ weapon ] ]]( self, weapon );
	}
}
