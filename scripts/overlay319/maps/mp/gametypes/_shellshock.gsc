// Clean-room multiplayer shellshock & explosion earthquake module.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	init();
}

init()
{
	precacheShellShock( "frag_grenade_mp" );
	precacheShellShock( "damage_mp" );
	precacheShellShock( "concussion_grenade_mp" );
}

shellshockOnDamage( cause, damage )
{
	if ( cause != "MOD_EXPLOSIVE" && cause != "MOD_GRENADE" && cause != "MOD_GRENADE_SPLASH" && cause != "MOD_PROJECTILE" && cause != "MOD_PROJECTILE_SPLASH" )
		return;

	if ( damage <= 10 )
		return;

	if ( isDefined( self.doingShellshock ) )
		return;

	duration = 1.0;
	if ( damage > 70 )
		duration = 2.0;
	else if ( damage > 40 )
		duration = 1.5;

	self shellShock( "frag_grenade_mp", duration );
}

endOnDeath()
{
	self waittill( "death" );
	self notify( "end_explode" );
}

grenade_earthQuake()
{
	self thread endOnDeath();
	self endon( "end_explode" );
	self waittill( "explode", position );
	playRumbleOnPosition( "grenade_rumble", position );
	earthquake( 0.3, 0.5, position, 400 );
}

c4_earthQuake()
{
	self thread endOnDeath();
	self endon( "end_explode" );
	self waittill( "explode", position );
	playRumbleOnPosition( "grenade_rumble", position );
	earthquake( 0.4, 0.5, position, 512 );
}

barrel_earthQuake()
{
	position = self.origin;
	playRumbleOnPosition( "grenade_rumble", position );
	earthquake( 0.4, 0.5, position, 512 );
}

rcbomb_earthquake( position )
{
	playRumbleOnPosition( "grenade_rumble", position );
	earthquake( 0.4, 0.5, position, 512 );
}
