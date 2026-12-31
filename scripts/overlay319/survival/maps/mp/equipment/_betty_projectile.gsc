// Clean-room Survival Bouncing Betty mine helper for _survival_equipment.gsc.
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	if ( codol_isModelMounted( "projectile_bouncing_betty_grenade" ) )
		precacheModel( "projectile_bouncing_betty_grenade" );
}

spawnMine()
{
	mine = spawn( "script_model", self.origin );
	if ( codol_isModelMounted( "projectile_bouncing_betty_grenade" ) )
		mine setModel( "projectile_bouncing_betty_grenade" );
	else
		mine setModel( "tag_origin" );
	mine.angles = ( 0, self.angles[ 1 ], 0 );
	return mine;
}

jump()
{
	if ( !isDefined( self ) )
		return;
	self moveZ( 56, 0.35, 0.05, 0.1 );
	wait( 0.35 );
}

blast( attacker )
{
	if ( !isDefined( self ) )
		return;
	pos = self.origin;
	owner = self.owner;
	if ( isDefined( attacker ) && isPlayer( attacker ) )
		owner = attacker;
	radiusDamage( pos, 220, 260, 40, owner, "MOD_EXPLOSIVE", "bouncingbetty_mp" );
	self delete();
}
