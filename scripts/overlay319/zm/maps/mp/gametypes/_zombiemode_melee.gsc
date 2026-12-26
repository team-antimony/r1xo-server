// Zombies owns its loadout and spawn threads independently of multiplayer.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;

give( item, class_index )
{
	self.zm_bowie_knife = false;
	if ( isDefined( self.codolMeleeWeapon ) && self hasWeapon( self.codolMeleeWeapon ) )
		self takeWeapon( self.codolMeleeWeapon );
	self.codolMeleeWeapon = undefined;

	weapon = "none";
	if ( isDefined( class_index ) )
	{
		self codol_applyLoadoutMelee( class_index );
		weapon = self codol_getLoadoutSwordWeapon( class_index );
		if ( !isDefined( weapon ) )
			return;
	}
	else
		self codol_setCarriedKnife( "none" );

	if ( weapon == "none" )
	{
		weapon = "defaultknife_mp";
		if ( item != "none" )
			weapon = tableLookup( "mp/coKnifeStatsTable.csv", 0, item, 4 );
		if ( weapon == "" || !codol_weaponSourceAvailable( weapon ) )
			return;
	}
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
