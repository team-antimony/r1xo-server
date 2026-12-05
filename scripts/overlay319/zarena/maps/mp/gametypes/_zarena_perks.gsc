// Backpack perks for the zombie arena.
//
// WHY THIS FILE EXISTS. The zarena asset category compiles only its own
// script root (src/codol/script/codol_script_source.c searches
// <nativeOverlay>/<category>/ first, and the category is the value
// CODOL_ServerZoneType() returns, "zarena"). maps\mp\gametypes\
// _zombiemode_loadoutperks is therefore not reachable from here: naming it
// would be a compile-time module reference into a root that is not mounted
// for this category. The zm module is the one path this server has MEASURED
// working -- the live zm log carries
//
//   CoDOL zm backpack perks: class 55 slots [specialty_lightweight]
//     [specialty_toughness] [specialty_awareness] [specialty_null]
//     [specialty_null] [specialty_marathon]
//
// so this file re-implements the same contract against the same natives
// instead of inventing a second mechanism.
//
// THE CHAIN, and why each link is the one used:
//
//   codol_getLoadoutPerk( class, slot )   profile loadout perk name for one
//                                         of the six backpack positions
//                                         (codol_script_profile_loadout.c:1081,
//                                         CODOL_LOADOUT_PERKS == 6). Returns
//                                         "specialty_null" for an empty slot.
//   tableLookup / tableLookupByRow        mp/coPerkStatsTable.csv. The table
//                                         ships in common_mp, which
//                                         CODOL_LoadStartupArchives mounts for
//                                         EVERY asset category, so it resolves
//                                         under zarena exactly as under zm.
//   <player> setPerk( name )              codol_script_perks.c writes the
//                                         native perk slot in the playerState
//                                         extension and republishes the
//                                         aggregated ability mask/values
//                                         (CODOL_CommitPerkState). This is the
//                                         publication the client and the
//                                         native movement/damage code read;
//                                         a script variable would not be.
//   <player> getSelectedPerkModifierValue( id )
//                                         the same aggregated values, used by
//                                         the damage and revive overrides.
//
// The earlier implementation of this feature published only the
// ui_zarena_skill_list_* dvars. Those are HUD text for the arena skill page;
// codoMP_client_shipRetail.exe (20,918,752 bytes) contains no
// "ui_zarena_skill_list" string at all, so nothing consumed them and no perk
// was ever granted. The dvars are still published for the arena HUD, but they
// are no longer the whole of the feature.
// SPDX-License-Identifier: AGPL-3.0-or-later

PERK_TABLE = "mp/coPerkStatsTable.csv";

init()
{
	if ( getDvar( "scr_game_perks" ) == "" )
		setDvar( "scr_game_perks", 1 );
	level.zarena_perk_defs = [];
	for ( row = 0; row < 256; row++ )
	{
		name = tableLookupByRow( PERK_TABLE, row, 1 );
		if ( name == "" )
			break;
		slot = tableLookupByRow( PERK_TABLE, row, 5 );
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
		level.zarena_perk_defs[ name ] = info;
	}
	codolprintln( "CoDOL zarena perks: " + getArrayKeys( level.zarena_perk_defs ).size + " backpack perk definitions" );
}

/* Resolve a stored Pro selection into its base and upgrade, exactly as the MP
 * loadout and the zm backpack do. The base slot is validated without the
 * MP-only marketplace filtering, because specialty_*_zm rows are legitimate
 * Zombies backpack choices. */
grant_pair( name, slot )
{
	pair = [];
	pair[ 0 ] = "specialty_null";
	pair[ 1 ] = "specialty_null";
	if ( !getDvarInt( "scr_game_perks" ) )
		return pair;
	if ( !isDefined( name ) || !isDefined( level.zarena_perk_defs[ name ] ) )
		return pair;
	info = level.zarena_perk_defs[ name ];
	// Positions 4..6 are extra choices, not perk4/deathstreak categories.
	if ( slot > 3 )
		slot = int( getSubStr( info.slot, info.slot.size - 1, info.slot.size ) );
	if ( info.slot == "perk" + slot )
	{
		pair[ 0 ] = name;
		upgrade = tableLookup( PERK_TABLE, 1, name, 8 );
		if ( isDefined( level.zarena_perk_defs[ upgrade ] ) &&
		     level.zarena_perk_defs[ upgrade ].slot == "upgrade" + slot )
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

/* Grant the backpack's six perk positions. `index` is the profile loadout
 * class index (character * 5 + bag), the same value codol_getLoadoutWeapon
 * takes in give_loadout(). Read and validate everything before mutating, so a
 * refused or empty class keeps the current skills. */
give( index )
{
	if ( !isDefined( index ) || index < 0 || index >= 60 )
		return false;
	next = [];
	seen = [];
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

	// Remove only selections the player still owns, so a bag change never
	// strips a perk some other subsystem granted.
	if ( isDefined( self.zarena_backpack_perks ) )
	{
		foreach ( previous in self.zarena_backpack_perks )
		{
			foreach ( perk in previous )
			{
				if ( perk != "specialty_null" && self hasPerk( perk ) )
					self unsetPerk( perk );
			}
		}
	}
	self.zarena_backpack_perks = next;
	for ( slot = 0; slot < next.size; slot++ )
	{
		foreach ( perk in next[ slot ] )
		{
			if ( perk != "specialty_null" )
				self setPerk( perk );
		}
	}

	message = "CoDOL zarena perks: class " + index + " slots";
	for ( slot = 0; slot < next.size; slot++ )
		message += " [" + next[ slot ][ 0 ] + "]";
	codolprintln( message );
	return true;
}

/* Defensive modifiers. The multiplayer gametype applies these from its own
 * damage callback; the arena owns its callback (Callback_PlayerDamage ->
 * finishPlayerDamage), so it has to apply them before handing the hit to the
 * native path -- the same ordering _zombiemode.gsc uses. */
damage_override( damage, meansofdeath )
{
	scale = undefined;
	if ( meansofdeath == "MOD_FALLING" )
		scale = self getSelectedPerkModifierValue( "modFallDamageScale" );
	else if ( meansofdeath == "MOD_EXPLOSIVE" || meansofdeath == "MOD_EXPLOSIVE_SPLASH" ||
	          meansofdeath == "MOD_GRENADE" || meansofdeath == "MOD_GRENADE_SPLASH" ||
	          meansofdeath == "MOD_PROJECTILE" || meansofdeath == "MOD_PROJECTILE_SPLASH" )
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
