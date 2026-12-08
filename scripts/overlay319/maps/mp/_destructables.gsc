// Clean-room multiplayer destructible entity initializer.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	ents = getEntArray( "destructable", "targetname" );
	for ( i = 0; i < ents.size; i++ )
		ents[ i ] thread destructable_think();
}

destructable_think()
{
	self setCanDamage( true );
	for ( ;; )
	{
		self waittill( "damage", amount, attacker, direction_vec, point, type );
		if ( !isDefined( amount ) || amount <= 0 )
			continue;

		self delete();
		return;
	}
}
