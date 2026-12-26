// Modified for r1xo-server (2026-12): guard codol_readEquipment when player has no profile upload; seed offhand start ammo via giveStartAmmo.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Lightweight shared equipment helpers usable by MP and PvE modes without
// pulling in maps/mp/gametypes/_class, _weapons, or _utility.

// Resolve behavior through the same native family that qualified the actual
// definition. Damage, inventory and appearance keep their original identity.
equipmentFamily( weapon )
{
	if ( !isDefined( weapon ) || weapon == "" || weapon == "none" )
		return "none";
	equipment = codol_getEquipmentInfo( weapon );
	if ( isDefined( equipment ) )
		return equipment["family"];
	return weapon;
}

// Preserve all three profile members. The profile's tactical/special order
// differs from the C1 button order (+frag, +smoke, +tact).
codol_readEquipment( classIndex )
{
	items = [];
	if ( !self codol_hasProfileUpload() )
	{
		items[0] = "none";
		items[1] = "none";
		items[2] = "none";
		items[3] = 0;
		items[4] = 0;
		return items;
	}
	items[0] = self codol_getLoadoutItem( classIndex, "lethal" );
	items[1] = self codol_getLoadoutItem( classIndex, "tactical" );
	items[2] = self codol_getLoadoutItem( classIndex, "special" );
	items[3] = self codol_getLoadoutAmmoCount( classIndex, 0 );
	items[4] = self codol_getLoadoutAmmoCount( classIndex, 1 );
	return items;
}

codol_giveEquipment( items, perkCallback )
{
	weapons = [];
	for ( slot = 0; slot < 3; slot++ )
	{
		item = items[slot];
		weapons[slot] = "none";
		if ( item == "none" || item == "" || item == "specialty_null" )
			continue;
		if ( item == "specialty_blastshield" )
		{
			if ( isDefined( perkCallback ) )
				self [[ perkCallback ]]( item );
			else
				self setPerk( item );
			continue;
		}
		if ( item == "specialty_tacticalinsertion" )
		{
			if ( isDefined( perkCallback ) )
				self [[ perkCallback ]]( item );
			else
				self setPerk( item );
			weapon = "flare_mp";
		}
		else if ( isSubStr( item, "_mp" ) )
			weapon = item;
		else
			weapon = item + "_mp";
		// An equipment row with no weapon of that name (C1's call for support
		// is specialty_callforsupport; its flare_callforsupport behaviour is not
		// ported) would make giveWeapon raise a script error and stop the server.
		if ( !codol_isWeaponMounted( weapon ) )
		{
			codolPrintLn( "CoDOL loadout: " + self.name + " equipment " + item + " has no weapon " + weapon + "; skipped" );
			continue;
		}
		// giveWeapon already seeds the authored ammo. Re-running that grant
		// counts reserve but not this clip, and can grant the same item twice.
		self giveWeapon( weapon );
		if ( !self hasWeapon( weapon ) )
			continue;
		self giveStartAmmo( weapon );
		// Pick10 changes the selected lethal/tactical clip, not the reserve
		// pool (which may belong to another weapon too). Special equipment
		// and copied arrays without counts keep their first initialization.
		if ( slot < 2 && isDefined( items[slot + 3] ) && items[slot + 3] > 1 )
			self setWeaponAmmoClip( weapon, items[slot + 3] );
		weapons[slot] = weapon;
	}
	self setOffhandEquipment( weapons[0], weapons[2], weapons[1] );
	self.codolEquipment = items;
}
