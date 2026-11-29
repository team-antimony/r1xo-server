// Zombies owns its loadout and spawn threads independently of multiplayer.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;

give( item, sword )
{
	self.zm_bowie_knife = false;
	// 3.19 carries the gun-melee knife as a coKnifeStatsTable row (ps+1012 / es+104): the zombies knife
	self codol_setMeleeKnife( "zknife_standard" );
	if ( isDefined( self.codolMeleeWeapon ) && self hasWeapon( self.codolMeleeWeapon ) )
		self takeWeapon( self.codolMeleeWeapon );
	self.codolMeleeWeapon = undefined;
	weapon = "defaultknife_mp";
	if ( item != "none" )
		weapon = tableLookup( "mp/coKnifeStatsTable.csv", 0, item, 4 );
	// swordWpn is the equipped, selectable blade; meleeWpn only selects the
	// gun's quick-melee knife. Keep that carried row, but hold the actual blade.
	if ( isDefined( sword ) && sword != "none" )
	{
		if ( !codol_weaponSourceAvailable( sword ) )
			return;
		weapon = codol_getDefaultWeapon( sword );
	}
	else if ( weapon == "" || !codol_weaponSourceAvailable( weapon ) )
		return;
	if ( weapon == "" || weapon == "none" )
		return;
	self giveWeapon( weapon );
	if ( self hasWeapon( weapon ) )
		self.codolMeleeWeapon = weapon;
	codolPrintLn( "CoDOL zm melee: knife [" + item + "] selected [" + weapon + "]" );
}

// Bowie has no standalone WeaponDef. Its damage comes from the retail knife row.
give_box_bowie()
{
	if ( tableLookup( "mp/coKnifeStatsTable.csv", 0, "zknife_bowie", 5 ) == "" )
		return false;
	self.zm_bowie_knife = true;
	self codol_setMeleeKnife( "zknife_bowie" );	// row 19 on 3.19: the Bowie is drawn on a gun melee
	codolPrintLn( "CoDOL zm melee: box Bowie upgrade granted" );
	return true;
}

box_bowie_damage( attacker, damage, means_of_death )
{
	if ( means_of_death == "MOD_MELEE" && isDefined( attacker ) && isPlayer( attacker ) &&
	     is_true( attacker.zm_bowie_knife ) )
		return int( tableLookup( "mp/coKnifeStatsTable.csv", 0, "zknife_bowie", 5 ) );
	return damage;
}

watch_hold()
{
	self notify( "zm_melee_restart" );
	self endon( "zm_melee_restart" );
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "end_game" );
	held_since = undefined;
	consumed = false;
	for ( ;; )
	{
		if ( !self meleeButtonPressed() )
		{
			held_since = undefined;
			consumed = false;
		}
		else if ( !consumed )
		{
			if ( !isDefined( held_since ) )
				held_since = getTime();
			if ( getTime() - held_since >= 500 )
			{
				consumed = true;
				if ( isAlive( self ) && !self.laststand && !self.is_drinking &&
					 !is_true( self.disabledWeapon ) && !is_true( self.disabledWeaponSwitch ) &&
					 isDefined( self.codolMeleeWeapon ) && self hasWeapon( self.codolMeleeWeapon ) &&
					 self getCurrentWeapon() != self.codolMeleeWeapon )
					self switchToWeapon( self.codolMeleeWeapon );
			}
		}
		wait 0.05;
	}
}
