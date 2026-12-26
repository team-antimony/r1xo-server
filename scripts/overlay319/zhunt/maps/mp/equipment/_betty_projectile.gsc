// Clean-room bouncing betty projectile helper for r1xo-server Zombie Hunter.
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	if ( !isDefined( level._r1_betty_fx ) )
		level._r1_betty_fx = loadfx( "explosions/grenadeExp_concrete_1" );
}

spawnMine()
{
	origin = self.origin;
	trace = bulletTrace( origin + ( 0, 0, 18 ), origin - ( 0, 0, 64 ), false, self );
	if ( trace["fraction"] < 1.0 )
		origin = trace["position"];

	mine = spawn( "script_model", origin );
	mine.angles = ( 0, self.angles[1], 0 );
	if ( codol_isModelMounted( "weapon_bouncing_betty" ) )
		mine setModel( "weapon_bouncing_betty" );
	else if ( codol_isModelMounted( "weapon_claymore" ) )
		mine setModel( "weapon_claymore" );
	mine.owner = self;
	mine.team = self.team;
	return mine;
}

jump()
{
	self endon( "death" );
	if ( !isDefined( self ) )
		return;
	self moveZ( 56, 0.35, 0.05, 0.25 );
	self rotateYaw( 360, 0.35 );
	wait 0.35;
}

blast( attacker )
{
	if ( !isDefined( self ) )
		return;
	pos = self.origin;
	if ( isDefined( level._r1_betty_fx ) )
		playFX( level._r1_betty_fx, pos );
	if ( !isDefined( attacker ) && isDefined( self.owner ) )
		attacker = self.owner;
	if ( isDefined( attacker ) )
		radiusDamage( pos, 220, 320, 90, attacker, "MOD_EXPLOSIVE", "frag_grenade_mp" );
	else
		radiusDamage( pos, 220, 320, 90 );
	self delete();
}
