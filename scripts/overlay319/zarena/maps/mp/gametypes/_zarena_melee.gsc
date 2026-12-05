// Island player blades use the Zombie Siege give/hold path.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;

give( item, class_index )
{
	self.codolMeleeWeapon = undefined;
	weapon = undefined;
	if ( isDefined( class_index ) )
	{
		// The two profile fields have different native consumers. Applying
		// both records also gives ownership to each real selectable carrier.
		self codol_applyLoadoutMelee( class_index );
		applied = self codol_applyLoadoutSword( class_index );
		if ( !isDefined( applied ) || !applied )
			return;
		weapon = self codol_getOwnedMeleeWeapon();
	}
	else
	{
		self codol_clearLoadoutSword();
		self codol_setCarriedKnife( "none" );
	}
	if ( !isDefined( weapon ) || weapon == "none" )
	{
		// An empty blade choice keeps the original default knife available.
		// Source probes accept base names only, never composed sword recipes.
		weapon = "defaultknife_mp";
		if ( !codol_weaponSourceAvailable( weapon ) )
			return;
		self giveWeapon( weapon );
	}
	if ( self hasWeapon( weapon ) )
		self.codolMeleeWeapon = weapon;
	codolPrintLn( "CoDOL zarena melee: knife [" + item + "] selected [" + weapon + "]" );
}

watch_hold()
{
	self notify( "zarena_melee_restart" );
	self endon( "zarena_melee_restart" );
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "zarena_end_game" );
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
				if ( isAlive( self ) && !self.laststand && ( !isDefined( self.is_drinking ) || !self.is_drinking ) &&
					 !is_true( self.disabledWeapon ) && !is_true( self.disabledWeaponSwitch ) &&
					 isDefined( self.codolMeleeWeapon ) && self hasWeapon( self.codolMeleeWeapon ) &&
					 self getCurrentWeapon() != self.codolMeleeWeapon )
					self switchToWeapon( self.codolMeleeWeapon );
			}
		}
		wait 0.05;
	}
}
