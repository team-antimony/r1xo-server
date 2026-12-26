// SPDX-License-Identifier: AGPL-3.0-or-later
// SF_WEAPON_GPAS12SLICK_MP_DESC describes damage over time against PvE enemies.
#include maps\mp\gametypes\_zombiemode_utility;

apply_corrosion( attacker, weapon )
{
	if ( !is_true( self.is_zombie ) || !isAlive( self ) ||
	     !isDefined( attacker ) || !isPlayer( attacker ) ||
	     !isDefined( weapon ) || codol_getWeaponBaseName( weapon ) != "gpas12slick_mp" )
		return;

	// Pellets and subsequent shots refresh one effect per victim.
	corrosion = self.zm_slick_corrosion;
	start = !isDefined( corrosion );
	if ( start )
	{
		corrosion = spawnStruct();
		self.zm_slick_corrosion = corrosion;
	}
	corrosion.attacker = attacker;
	corrosion.weapon = weapon;
	corrosion.ticks = 6;
	if ( start )
		self thread corrosion_ticks( corrosion );
}

corrosion_ticks( corrosion )
{
	self endon( "death" );
	level endon( "end_game" );
	damage = 7;
	while ( corrosion.ticks > 0 )
	{
		wait 0.5;
		attacker = corrosion.attacker;
		if ( !isAlive( self ) || is_true( level.gameEnded ) ||
		     !isDefined( attacker ) || !isPlayer( attacker ) )
			break;
		corrosion.ticks--;
		// Award before committing the damage so the lethal tick also counts.
		self maps\mp\gametypes\_zombiemode_score::add_damage_energy( attacker, damage, corrosion.weapon, "MOD_GAS" );
		// Commit the fixed tick without applying the direct-hit multipliers again.
		self finishActorDamage( attacker, attacker, damage, level.iDFLAGS_NO_KNOCKBACK,
			"MOD_GAS", corrosion.weapon, self.origin, ( 0, 0, 1 ), "none", 0 );
	}
	self.zm_slick_corrosion = undefined;
}
